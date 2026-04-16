import SwiftUI

@main
struct BuddyCutApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(model)
        }
        .defaultSize(width: 1400, height: 860)

        Settings {
            SettingsView()
                .environment(model)
                .frame(width: 520)
                .padding(24)
        }
        .commands {
            CommandGroup(after: .newItem) {
                Button("Import Video…") {
                    model.chooseImportVideo()
                }
                .keyboardShortcut("o")

                Button("Export Edited Video…") {
                    model.chooseExportDestination()
                }
                .keyboardShortcut("e")
                .disabled(!model.canExport)
            }
        }
    }
}
