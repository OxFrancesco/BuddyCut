import AVFoundation
import AppKit
import Observation
import SwiftUI

@MainActor
@Observable
final class AppModel {
    var mediaSession: MediaSession?
    var player = AVPlayer()
    var previewAsset: AVAsset?
    var sourceAsset: AVURLAsset?
    var envelopeAnalysis: AudioEnvelopeAnalysis?
    var transcriptWords: [TranscriptWord] = []
    var silenceThreshold: SilenceThreshold = .oneSecond
    var silenceAnalysisStatus = TaskStatus.idle("Silence analysis pending")
    var transcriptionStatus = TaskStatus.idle("Transcription pending")
    var exportStatus = TaskStatus.idle("Ready")
    var errorMessage: String?
    var infoMessage = "Import a video to begin."
    var isImporting = false
    var undoManager = UndoManager()
    var lastExportURL: URL?

    private let audioEnvelopeService = AudioEnvelopeService()
    private let transcriptionService = TranscriptionService()
    private let compositionService = CompositionService()
    private let exportService = ExportService()
    private let keychainService = KeychainService()
    private let keepPadding: TimeInterval = 0.12

    private var importTask: Task<Void, Never>?
    private var rebuildTask: Task<Void, Never>?

    var canExport: Bool {
        mediaSession != nil && exportStatus.isRunning == false
    }

    var canAdjustThreshold: Bool {
        envelopeAnalysis != nil && isImporting == false
    }

    var visibleTranscriptWords: [TranscriptWord] {
        transcriptWords.filter { !$0.isDeleted }
    }

    var transcriptSegments: [TranscriptSegment] {
        TranscriptSegmentation.makeSegments(from: visibleTranscriptWords)
    }

    var silenceRegions: [SilenceRegion] {
        guard
            let analysis = envelopeAnalysis,
            let session = mediaSession,
            let minimumDuration = silenceThreshold.minimumDuration
        else {
            return []
        }

        return analysis.silenceRegions(minimumDuration: minimumDuration, totalDuration: session.sourceDuration)
    }

    var transcriptCutRegions: [CutRegion] {
        var regions: [CutRegion] = []
        var currentStart: TimeInterval?
        var currentEnd: TimeInterval?

        for word in transcriptWords where word.isDeleted {
            if let end = currentEnd, word.start <= end + 0.03 {
                currentEnd = max(end, word.end)
            } else {
                if let start = currentStart, let end = currentEnd {
                    regions.append(CutRegion(start: start, end: end, source: .transcript))
                }
                currentStart = word.start
                currentEnd = word.end
            }
        }

        if let start = currentStart, let end = currentEnd {
            regions.append(CutRegion(start: start, end: end, source: .transcript))
        }

        return regions
    }

    var silenceCutRegions: [CutRegion] {
        silenceRegions.compactMap { region in
            let trimmedStart = region.start + keepPadding
            let trimmedEnd = region.end - keepPadding
            guard trimmedEnd - trimmedStart > 0.05 else { return nil }
            return CutRegion(start: trimmedStart, end: trimmedEnd, source: .silence)
        }
    }

    var editDecisionList: EditDecisionList {
        EditDecisionList(
            totalDuration: mediaSession?.sourceDuration ?? 0,
            cutRegions: transcriptCutRegions + silenceCutRegions
        )
    }

    var removedDuration: TimeInterval {
        max(0, (mediaSession?.sourceDuration ?? 0) - editDecisionList.outputDuration)
    }

    func chooseImportVideo() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.movie, .mpeg4Movie, .quickTimeMovie]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canCreateDirectories = false

        guard panel.runModal() == .OK, let url = panel.url else { return }
        loadVideo(from: url)
    }

    func loadVideo(from url: URL) {
        importTask?.cancel()
        rebuildTask?.cancel()

        isImporting = true
        errorMessage = nil
        infoMessage = "Loading \(url.lastPathComponent)…"
        silenceAnalysisStatus = .running("Analyzing silence", nil)
        transcriptionStatus = .running("Extracting audio for transcription", nil)
        exportStatus = .idle("Ready")
        transcriptWords = []
        envelopeAnalysis = nil
        mediaSession = nil
        lastExportURL = nil

        let asset = AVURLAsset(url: url)
        sourceAsset = asset
        previewAsset = asset
        player.replaceCurrentItem(with: AVPlayerItem(asset: asset))

        importTask = Task { [weak self] in
            guard let self else { return }
            do {
                try Task.checkCancellation()
                let duration = try await asset.load(.duration).secondsValue
                let videoTracks = try await asset.loadTracks(withMediaType: .video)
                let naturalSize = try await videoTracks.first?.load(.naturalSize) ?? .zero

                self.mediaSession = MediaSession(
                    sourceURL: url,
                    displayName: url.lastPathComponent,
                    sourceDuration: duration,
                    naturalSize: naturalSize,
                    outputDuration: duration
                )

                async let envelopeResult = self.runEnvelopeAnalysis(for: asset)
                async let transcriptionResult = self.runTranscription(for: asset)
                _ = await (envelopeResult, transcriptionResult)

                self.schedulePreviewRebuild(immediate: true)
                self.infoMessage = "Loaded \(url.lastPathComponent)"
            } catch is CancellationError {
                self.infoMessage = "Import cancelled."
            } catch {
                self.errorMessage = error.localizedDescription
                self.infoMessage = "Import failed."
                self.silenceAnalysisStatus = .failed(error.localizedDescription)
            }

            self.isImporting = false
        }
    }

    private func runEnvelopeAnalysis(for asset: AVURLAsset) async {
        do {
            let analysis = try await audioEnvelopeService.analyze(assetURL: asset.url)
            if Task.isCancelled { return }
            envelopeAnalysis = analysis
            silenceAnalysisStatus = .completed("Silence analysis complete")
        } catch {
            if Task.isCancelled { return }
            silenceAnalysisStatus = .failed(error.localizedDescription)
        }
    }

    private func runTranscription(for asset: AVURLAsset) async {
        guard let apiKey = keychainService.loadAPIKey(), !apiKey.isEmpty else {
            transcriptionStatus = .failed("Missing ElevenLabs API key. Add it in Settings.")
            return
        }

        do {
            let words = try await transcriptionService.transcribe(assetURL: asset.url, apiKey: apiKey)
            if Task.isCancelled { return }
            transcriptWords = words
            transcriptionStatus = .completed("Transcription complete")
        } catch {
            if Task.isCancelled { return }
            transcriptionStatus = .failed(error.localizedDescription)
        }
    }

    func updateSilenceThreshold(_ threshold: SilenceThreshold) {
        guard silenceThreshold != threshold else { return }
        let previous = silenceThreshold
        undoManager.registerUndo(withTarget: self) { model in
            model.updateSilenceThreshold(previous)
        }
        silenceThreshold = threshold
        schedulePreviewRebuild()
    }

    func deleteTranscriptWordIDs(_ ids: Set<UUID>) {
        guard !ids.isEmpty else { return }
        let previousWords = transcriptWords
        let expanded = expandedDeletionIDs(from: ids)
        guard !expanded.isEmpty else { return }

        undoManager.registerUndo(withTarget: self) { model in
            model.restoreTranscriptWords(previousWords)
        }

        transcriptWords = transcriptWords.map { word in
            var copy = word
            if expanded.contains(word.id) {
                copy.isDeleted = true
            }
            return copy
        }

        infoMessage = "Deleted \(expanded.count) transcript tokens."
        schedulePreviewRebuild()
    }

    func restoreTranscriptWords(_ words: [TranscriptWord]) {
        transcriptWords = words
        schedulePreviewRebuild()
    }

    func undoLastEdit() {
        undoManager.undo()
    }

    func chooseExportDestination() {
        guard let sourceAsset else { return }

        let panel = NSSavePanel()
        panel.allowedContentTypes = [.quickTimeMovie, .mpeg4Movie]
        panel.canCreateDirectories = true
        panel.nameFieldStringValue = suggestedExportName

        guard panel.runModal() == .OK, let url = panel.url else { return }

        Task {
            do {
                exportStatus = .running("Exporting edited video", nil)
                let exported = try await exportService.export(asset: sourceAsset, decisionList: editDecisionList, to: url)
                lastExportURL = exported
                exportStatus = .completed("Export complete")
                infoMessage = "Exported to \(exported.path)"
            } catch {
                exportStatus = .failed(error.localizedDescription)
                errorMessage = error.localizedDescription
            }
        }
    }

    func saveAPIKey(_ key: String) throws {
        try keychainService.saveAPIKey(key)
    }

    func currentAPIKey() -> String {
        keychainService.loadAPIKey() ?? ""
    }

    private func schedulePreviewRebuild(immediate: Bool = false) {
        rebuildTask?.cancel()
        rebuildTask = Task { [weak self] in
            guard let self else { return }
            if !immediate {
                try? await Task.sleep(for: .milliseconds(150))
            }
            await self.rebuildPreview()
        }
    }

    private func rebuildPreview() async {
        guard let sourceAsset, let session = mediaSession else { return }
        do {
            let result = try await compositionService.buildPreviewAsset(from: sourceAsset, decisionList: editDecisionList)
            previewAsset = result.asset
            mediaSession = MediaSession(
                sourceURL: session.sourceURL,
                displayName: session.displayName,
                sourceDuration: session.sourceDuration,
                naturalSize: session.naturalSize,
                outputDuration: result.outputDuration
            )

            let item = AVPlayerItem(asset: result.asset)
            player.replaceCurrentItem(with: item)
            await player.seek(to: .zero)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func expandedDeletionIDs(from ids: Set<UUID>) -> Set<UUID> {
        guard !ids.isEmpty else { return [] }
        let ordered = transcriptWords.enumerated().filter { !($0.element.isDeleted) }
        guard
            let firstIndex = ordered.first(where: { ids.contains($0.element.id) })?.offset,
            let lastIndex = ordered.last(where: { ids.contains($0.element.id) })?.offset
        else {
            return []
        }

        return Set(transcriptWords[firstIndex...lastIndex].map(\.id))
    }

    private var suggestedExportName: String {
        let base = mediaSession?.sourceURL.deletingPathExtension().lastPathComponent ?? "BuddyCut Export"
        return "\(base) - BuddyCut.mov"
    }
}

struct TaskStatus: Equatable {
    enum Phase: Equatable {
        case idle
        case running
        case completed
        case failed
    }

    var phase: Phase
    var message: String
    var progress: Double?

    static func idle(_ message: String) -> TaskStatus {
        TaskStatus(phase: .idle, message: message, progress: nil)
    }

    static func running(_ message: String, _ progress: Double?) -> TaskStatus {
        TaskStatus(phase: .running, message: message, progress: progress)
    }

    static func completed(_ message: String) -> TaskStatus {
        TaskStatus(phase: .completed, message: message, progress: 1)
    }

    static func failed(_ message: String) -> TaskStatus {
        TaskStatus(phase: .failed, message: message, progress: nil)
    }

    var isRunning: Bool { phase == .running }
}
