import AppKit
import SwiftUI

struct TranscriptEditorView: NSViewRepresentable {
    let words: [TranscriptWord]
    let onDeleteTokens: (Set<UUID>) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onDeleteTokens: onDeleteTokens)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        scrollView.hasVerticalScroller = true

        let textView = NSTextView(usingTextLayoutManager: true)
        textView.isRichText = false
        textView.isEditable = true
        textView.isSelectable = true
        textView.delegate = context.coordinator
        textView.drawsBackground = false
        textView.usesAdaptiveColorMappingForDarkAppearance = true
        textView.font = .monospacedSystemFont(ofSize: 14, weight: .regular)
        textView.textContainerInset = NSSize(width: 14, height: 16)

        scrollView.documentView = textView
        context.coordinator.textView = textView
        context.coordinator.render(words: words)
        return scrollView
    }

    func updateNSView(_ nsView: NSScrollView, context: Context) {
        context.coordinator.render(words: words)
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        struct TokenRange {
            let id: UUID
            let range: NSRange
        }

        weak var textView: NSTextView?
        private let onDeleteTokens: (Set<UUID>) -> Void
        private var tokenRanges: [TokenRange] = []
        private var renderedSignature = ""
        private var isApplyingProgrammaticUpdate = false

        init(onDeleteTokens: @escaping (Set<UUID>) -> Void) {
            self.onDeleteTokens = onDeleteTokens
        }

        @MainActor
        func render(words: [TranscriptWord]) {
            let visibleWords = words.filter { !$0.isDeleted }
            let signature = visibleWords.map(\.id.uuidString).joined(separator: "|")
            guard signature != renderedSignature || isApplyingProgrammaticUpdate == false else { return }

            let rendered = Self.renderedContent(for: visibleWords)
            tokenRanges = rendered.ranges
            renderedSignature = signature

            guard let textView else { return }
            isApplyingProgrammaticUpdate = true
            textView.textStorage?.setAttributedString(rendered.text)
            isApplyingProgrammaticUpdate = false
        }

        @MainActor
        func textView(_ textView: NSTextView, shouldChangeTextIn affectedCharRange: NSRange, replacementString: String?) -> Bool {
            guard !isApplyingProgrammaticUpdate else { return false }

            if let replacementString, replacementString.isEmpty == false {
                NSSound.beep()
                return false
            }

            let selectedIDs = idsToDelete(for: affectedCharRange, in: textView)
            guard !selectedIDs.isEmpty else {
                NSSound.beep()
                return false
            }

            onDeleteTokens(selectedIDs)
            return false
        }

        @MainActor
        private func idsToDelete(for range: NSRange, in textView: NSTextView) -> Set<UUID> {
            let effectiveRange: NSRange
            if range.length == 0 {
                let selected = textView.selectedRange()
                if selected.length > 0 {
                    effectiveRange = selected
                } else if selected.location > 0 {
                    effectiveRange = NSRange(location: selected.location - 1, length: 1)
                } else {
                    effectiveRange = range
                }
            } else {
                effectiveRange = range
            }

            let ids = tokenRanges
                .filter { NSIntersectionRange($0.range, effectiveRange).length > 0 }
                .map(\.id)

            return Set(ids)
        }

        private static func renderedContent(for words: [TranscriptWord]) -> (text: NSAttributedString, ranges: [TokenRange]) {
            let attributed = NSMutableAttributedString()
            var ranges: [TokenRange] = []

            for word in words {
                let attributes: [NSAttributedString.Key: Any] = [
                    .foregroundColor: color(for: word),
                    .font: NSFont.monospacedSystemFont(ofSize: 14, weight: word.type == .word ? .regular : .medium)
                ]

                let displayText: String
                switch word.type {
                case .audioEvent:
                    displayText = "[\(word.text)]"
                default:
                    displayText = word.text
                }

                let range = NSRange(location: attributed.length, length: displayText.count)
                attributed.append(NSAttributedString(string: displayText, attributes: attributes))
                ranges.append(TokenRange(id: word.id, range: range))
            }

            return (attributed, ranges)
        }

        private static func color(for word: TranscriptWord) -> NSColor {
            switch word.type {
            case .word:
                return .labelColor
            case .spacing:
                return .secondaryLabelColor
            case .audioEvent:
                return .systemOrange
            }
        }
    }
}
