import AVFoundation
import Foundation

struct PreviewCompositionResult {
    let asset: AVAsset
    let outputDuration: TimeInterval
}

struct CompositionService {
    enum CompositionError: LocalizedError {
        case missingVideoTrack

        var errorDescription: String? {
            switch self {
            case .missingVideoTrack:
                return "The imported file does not contain a video track."
            }
        }
    }

    func buildPreviewAsset(from asset: AVAsset, decisionList: EditDecisionList) async throws -> PreviewCompositionResult {
        let signpost = BuddyCutTelemetry.composition.beginInterval("rebuild")
        defer { BuddyCutTelemetry.composition.endInterval("rebuild", signpost) }

        guard !decisionList.keepRanges.isEmpty else {
            return PreviewCompositionResult(asset: asset, outputDuration: 0)
        }

        guard !decisionList.cutRegions.isEmpty else {
            return PreviewCompositionResult(asset: asset, outputDuration: decisionList.totalDuration)
        }

        let videoTracks = try await asset.loadTracks(withMediaType: .video)
        guard let sourceVideoTrack = videoTracks.first else {
            throw CompositionError.missingVideoTrack
        }

        let audioTracks = try await asset.loadTracks(withMediaType: .audio)
        let composition = AVMutableComposition()
        let compositionVideoTrack = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid)
        let compositionAudioTracks = audioTracks.map { _ in
            composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)
        }

        compositionVideoTrack?.preferredTransform = try await sourceVideoTrack.load(.preferredTransform)

        var cursor = CMTime.zero
        for range in decisionList.keepRanges {
            let timeRange = CMTimeRange(start: range.start.asCMTime, end: range.end.asCMTime)
            try compositionVideoTrack?.insertTimeRange(timeRange, of: sourceVideoTrack, at: cursor)

            for (sourceTrack, outputTrack) in zip(audioTracks, compositionAudioTracks) {
                try outputTrack?.insertTimeRange(timeRange, of: sourceTrack, at: cursor)
            }

            cursor = cursor + timeRange.duration
        }

        return PreviewCompositionResult(asset: composition, outputDuration: cursor.secondsValue)
    }
}
