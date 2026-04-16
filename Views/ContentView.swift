import SwiftUI

struct ContentView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(spacing: 0) {
            StatusBannerView()

            HSplitView {
                ControlsSidebarView()
                    .frame(minWidth: 260, idealWidth: 280, maxWidth: 320)

                PlayerDetailView()
                    .frame(minWidth: 560, idealWidth: 720)

                TranscriptInspectorView()
                    .frame(minWidth: 340, idealWidth: 420)
            }
        }
        .frame(minWidth: 1200, minHeight: 780)
        .toolbar {
            ToolbarItemGroup {
                Button("Import Video…") {
                    model.chooseImportVideo()
                }

                Button("Export…") {
                    model.chooseExportDestination()
                }
                .disabled(!model.canExport)
            }
        }
    }
}
