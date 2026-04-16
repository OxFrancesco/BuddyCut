import SwiftUI

struct ControlsSidebarView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                section("Session") {
                    VStack(alignment: .leading, spacing: 10) {
                        Button("Import Video…") {
                            model.chooseImportVideo()
                        }
                        .buttonStyle(.borderedProminent)

                        if let session = model.mediaSession {
                            LabeledContent("File", value: session.displayName)
                            LabeledContent("Source", value: TimeFormatting.clockString(session.sourceDuration))
                            LabeledContent("Output", value: TimeFormatting.clockString(session.outputDuration))
                            LabeledContent("Removed", value: TimeFormatting.clockString(model.removedDuration))
                        } else {
                            Text("No video imported yet.")
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                section("Silence Removal") {
                    Picker("Silence threshold", selection: Binding(
                        get: { model.silenceThreshold },
                        set: { model.updateSilenceThreshold($0) }
                    )) {
                        ForEach(SilenceThreshold.allCases) { threshold in
                            Text(threshold.title).tag(threshold)
                        }
                    }
                    .pickerStyle(.segmented)
                    .disabled(!model.canAdjustThreshold)

                    Text("Silence analysis runs once. Threshold changes only refilter the cached envelope.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                section("Pipeline") {
                    TaskStatusView(title: "Silence", status: model.silenceAnalysisStatus)
                    TaskStatusView(title: "Transcription", status: model.transcriptionStatus)
                    TaskStatusView(title: "Export", status: model.exportStatus)
                }

                section("Edits") {
                    LabeledContent("Silent spans", value: "\(model.silenceRegions.count)")
                    LabeledContent("Transcript cuts", value: "\(model.transcriptCutRegions.count)")
                    LabeledContent("Merged cuts", value: "\(model.editDecisionList.cutRegions.count)")

                    Button("Undo Last Edit") {
                        model.undoLastEdit()
                    }
                    .disabled(model.undoManager.canUndo == false)
                }

                section("Output") {
                    Button("Export Edited Video…") {
                        model.chooseExportDestination()
                    }
                    .buttonStyle(.bordered)
                    .disabled(!model.canExport)

                    if let url = model.lastExportURL {
                        Text(url.path)
                            .font(.footnote.monospaced())
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    } else {
                        Text("Default export uses HEVC when available, then falls back to the highest compatible preset.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding(18)
        }
        .background(.regularMaterial)
    }

    @ViewBuilder
    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.headline)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(.quaternary.opacity(0.18), in: RoundedRectangle(cornerRadius: 12))
    }
}

private struct TaskStatusView: View {
    let title: String
    let status: TaskStatus

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                    .fontWeight(.medium)
                Spacer()
                Text(label)
                    .foregroundStyle(color)
            }
            Text(status.message)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    private var label: String {
        switch status.phase {
        case .idle: "Idle"
        case .running: "Running"
        case .completed: "Done"
        case .failed: "Failed"
        }
    }

    private var color: Color {
        switch status.phase {
        case .idle: .secondary
        case .running: .blue
        case .completed: .green
        case .failed: .red
        }
    }
}
