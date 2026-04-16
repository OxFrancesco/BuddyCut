import Foundation

enum TranscriptSegmentation {
    static func makeSegments(from words: [TranscriptWord]) -> [TranscriptSegment] {
        guard !words.isEmpty else { return [] }

        var segments: [TranscriptSegment] = []
        var bucket: [TranscriptWord] = []

        func flush() {
            guard let first = bucket.first, let last = bucket.last else { return }
            let text = bucket.map(\.text).joined()
            segments.append(TranscriptSegment(
                text: text.trimmingCharacters(in: .whitespacesAndNewlines),
                start: first.start,
                end: last.end,
                speakerID: first.speakerID
            ))
            bucket.removeAll(keepingCapacity: true)
        }

        for word in words where word.isDeleted == false {
            if let previous = bucket.last {
                let gap = word.start - previous.end
                let text = previous.text.trimmingCharacters(in: .whitespacesAndNewlines)
                let shouldFlush =
                    gap > 1.25 ||
                    previous.speakerID != word.speakerID ||
                    text.hasSuffix(".") ||
                    text.hasSuffix("!") ||
                    text.hasSuffix("?")

                if shouldFlush {
                    flush()
                }
            }

            bucket.append(word)
        }

        flush()
        return segments.filter { !$0.text.isEmpty }
    }
}
