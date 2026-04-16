import AVFoundation
import Foundation

struct ExportService {
    private let compositionService = CompositionService()

    func export(asset: AVAsset, decisionList: EditDecisionList, to outputURL: URL) async throws -> URL {
        let signpost = BuddyCutTelemetry.export.beginInterval("export")
        defer { BuddyCutTelemetry.export.endInterval("export", signpost) }

        let preview = try await compositionService.buildPreviewAsset(from: asset, decisionList: decisionList)
        let exportAsset = preview.asset
        let availablePresets = AVAssetExportSession.exportPresets(compatibleWith: exportAsset)

        let presetCandidates = [
            AVAssetExportPresetHEVCHighestQuality,
            AVAssetExportPresetHighestQuality
        ]

        guard let preset = presetCandidates.first(where: { availablePresets.contains($0) }) else {
            throw NSError(domain: "BuddyCut.Export", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "No compatible export preset was available for this composition."
            ])
        }

        guard let exportSession = AVAssetExportSession(asset: exportAsset, presetName: preset) else {
            throw NSError(domain: "BuddyCut.Export", code: 2, userInfo: [
                NSLocalizedDescriptionKey: "BuddyCut could not create an export session."
            ])
        }

        exportSession.shouldOptimizeForNetworkUse = false

        let outputTypes = exportSession.supportedFileTypes
        let fileType: AVFileType
        if preset == AVAssetExportPresetHEVCHighestQuality, outputTypes.contains(.mov) {
            fileType = .mov
        } else if outputTypes.contains(.mp4) {
            fileType = .mp4
        } else {
            fileType = outputTypes.first ?? .mov
        }

        try? FileManager.default.removeItem(at: outputURL)
        try await exportSession.export(to: outputURL, as: fileType)
        return outputURL
    }
}
