import AVFoundation
import Foundation

enum SilenceThreshold: String, CaseIterable, Identifiable, Codable {
    case off
    case oneSecond
    case twoSeconds
    case fourSeconds

    var id: String { rawValue }

    var title: String {
        switch self {
        case .off: "Off"
        case .oneSecond: "1s"
        case .twoSeconds: "2s"
        case .fourSeconds: "4s"
        }
    }

    var minimumDuration: TimeInterval? {
        switch self {
        case .off: nil
        case .oneSecond: 1
        case .twoSeconds: 2
        case .fourSeconds: 4
        }
    }
}

struct MediaSession {
    let sourceURL: URL
    let displayName: String
    let sourceDuration: TimeInterval
    let naturalSize: CGSize
    var outputDuration: TimeInterval
}

struct SilenceRegion: Identifiable, Equatable, Sendable {
    let id = UUID()
    var start: TimeInterval
    var end: TimeInterval
    var confidence: Double

    var duration: TimeInterval { max(0, end - start) }
}

struct TranscriptWord: Identifiable, Equatable, Codable, Sendable {
    enum Kind: String, Codable, Sendable {
        case word
        case spacing
        case audioEvent
    }

    var id: UUID
    var text: String
    var type: Kind
    var start: TimeInterval
    var end: TimeInterval
    var speakerID: String?
    var isDeleted: Bool

    var duration: TimeInterval { max(0, end - start) }
}

struct TranscriptSegment: Identifiable, Equatable, Sendable {
    let id = UUID()
    let text: String
    let start: TimeInterval
    let end: TimeInterval
    let speakerID: String?
}

struct TimeRange: Identifiable, Equatable, Sendable {
    let id = UUID()
    var start: TimeInterval
    var end: TimeInterval

    var duration: TimeInterval { max(0, end - start) }
}

struct CutRegion: Identifiable, Equatable, Sendable {
    enum Source: String, Sendable {
        case silence
        case transcript
    }

    let id = UUID()
    var start: TimeInterval
    var end: TimeInterval
    var source: Source

    var duration: TimeInterval { max(0, end - start) }
}

struct EditDecisionList: Equatable, Sendable {
    let totalDuration: TimeInterval
    let cutRegions: [CutRegion]

    init(totalDuration: TimeInterval, cutRegions: [CutRegion]) {
        self.totalDuration = max(0, totalDuration)
        self.cutRegions = EditDecisionList.merge(cutRegions, totalDuration: totalDuration)
    }

    var keepRanges: [TimeRange] {
        guard totalDuration > 0 else { return [] }
        guard !cutRegions.isEmpty else {
            return [TimeRange(start: 0, end: totalDuration)]
        }

        var cursor: TimeInterval = 0
        var ranges: [TimeRange] = []
        for cut in cutRegions {
            if cut.start > cursor {
                ranges.append(TimeRange(start: cursor, end: cut.start))
            }
            cursor = max(cursor, cut.end)
        }

        if cursor < totalDuration {
            ranges.append(TimeRange(start: cursor, end: totalDuration))
        }

        return ranges.filter { $0.duration > 0.001 }
    }

    var outputDuration: TimeInterval {
        keepRanges.reduce(0) { $0 + $1.duration }
    }

    func outputTime(forSourceTime sourceTime: TimeInterval) -> TimeInterval {
        var outputCursor: TimeInterval = 0
        for range in keepRanges {
            if sourceTime <= range.start {
                return outputCursor
            }
            if sourceTime < range.end {
                return outputCursor + (sourceTime - range.start)
            }
            outputCursor += range.duration
        }
        return outputDuration
    }

    func sourceTime(forOutputTime outputTime: TimeInterval) -> TimeInterval {
        var outputCursor: TimeInterval = 0
        for range in keepRanges {
            let nextCursor = outputCursor + range.duration
            if outputTime <= nextCursor {
                return range.start + max(0, outputTime - outputCursor)
            }
            outputCursor = nextCursor
        }
        return totalDuration
    }

    private static func merge(_ cuts: [CutRegion], totalDuration: TimeInterval) -> [CutRegion] {
        let clipped = cuts
            .map { cut in
                CutRegion(
                    start: min(max(0, cut.start), totalDuration),
                    end: min(max(0, cut.end), totalDuration),
                    source: cut.source
                )
            }
            .filter { $0.duration > 0.001 }
            .sorted { lhs, rhs in
                if lhs.start == rhs.start {
                    return lhs.end < rhs.end
                }
                return lhs.start < rhs.start
            }

        guard var current = clipped.first else { return [] }
        var merged: [CutRegion] = []

        for cut in clipped.dropFirst() {
            if cut.start <= current.end + 0.0005 {
                current.end = max(current.end, cut.end)
                if cut.source == .transcript {
                    current.source = .transcript
                }
            } else {
                merged.append(current)
                current = cut
            }
        }

        merged.append(current)
        return merged
    }
}

struct AudioEnvelopeSample: Equatable, Sendable {
    let time: TimeInterval
    let rms: Float
}

struct AudioEnvelopeAnalysis: Equatable, Sendable {
    let sampleRate: Double
    let windowDuration: TimeInterval
    let hopDuration: TimeInterval
    let quietCutoff: Float
    let samples: [AudioEnvelopeSample]

    func silenceRegions(minimumDuration: TimeInterval, totalDuration: TimeInterval) -> [SilenceRegion] {
        guard minimumDuration > 0, !samples.isEmpty else { return [] }

        var regions: [SilenceRegion] = []
        var regionStart: TimeInterval?
        var quietValues: [Float] = []

        func finishRegion(at end: TimeInterval) {
            guard let start = regionStart else { return }
            let duration = end - start
            if duration >= minimumDuration {
                let avg = quietValues.isEmpty ? quietCutoff : quietValues.reduce(0, +) / Float(quietValues.count)
                let confidence = quietCutoff <= 0 ? 0.5 : max(0, min(1, Double((quietCutoff - avg) / quietCutoff)))
                regions.append(SilenceRegion(start: start, end: end, confidence: confidence))
            }
            regionStart = nil
            quietValues.removeAll(keepingCapacity: true)
        }

        for sample in samples {
            if sample.rms <= quietCutoff {
                if regionStart == nil {
                    regionStart = sample.time
                }
                quietValues.append(sample.rms)
            } else if regionStart != nil {
                finishRegion(at: sample.time + hopDuration)
            }
        }

        finishRegion(at: totalDuration)
        return regions
    }
}
