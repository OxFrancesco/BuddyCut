import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var apiKey = ""
    @State private var saveMessage = ""

    var body: some View {
        Form {
            Section("ElevenLabs") {
                SecureField("API key", text: $apiKey)
                    .textFieldStyle(.roundedBorder)

                HStack {
                    Button("Save API Key") {
                        do {
                            try model.saveAPIKey(apiKey.trimmingCharacters(in: .whitespacesAndNewlines))
                            saveMessage = "Saved to the macOS Keychain."
                        } catch {
                            saveMessage = error.localizedDescription
                        }
                    }
                    .buttonStyle(.borderedProminent)

                    if !saveMessage.isEmpty {
                        Text(saveMessage)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Section("Privacy") {
                Text("BuddyCut only uploads extracted audio to ElevenLabs for transcription. Video editing and export stay local.")
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .onAppear {
            apiKey = model.currentAPIKey()
        }
    }
}
