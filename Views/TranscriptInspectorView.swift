import SwiftUI

struct TranscriptInspectorView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Transcript")
                        .font(.title3.weight(.semibold))
                    Text("Select words and press Delete to cut matching media.")
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text("\(model.visibleTranscriptWords.filter { $0.type == .word }.count) words")
                    .font(.headline.monospacedDigit())
            }

            TranscriptEditorView(words: model.transcriptWords) { ids in
                model.deleteTranscriptWordIDs(ids)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            VStack(alignment: .leading, spacing: 8) {
                Text("Derived Segments")
                    .font(.headline)

                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 6) {
                        ForEach(model.transcriptSegments) { segment in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(segment.text)
                                Text("\(TimeFormatting.clockString(segment.start)) - \(TimeFormatting.clockString(segment.end))")
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
                .frame(maxHeight: 180)
            }
            .padding(14)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
        }
        .padding(20)
    }
}
