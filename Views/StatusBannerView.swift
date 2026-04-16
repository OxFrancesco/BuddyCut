import SwiftUI

struct StatusBannerView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(spacing: 0) {
            if let error = model.errorMessage, !error.isEmpty {
                banner(title: "Error", message: error, color: .red.opacity(0.12), textColor: .red)
            } else {
                banner(title: "Status", message: model.infoMessage, color: .blue.opacity(0.08), textColor: .primary)
            }
        }
    }

    private func banner(title: String, message: String, color: Color, textColor: Color) -> some View {
        HStack(spacing: 12) {
            Text(title)
                .font(.headline)
            Text(message)
                .foregroundStyle(textColor)
            Spacer()
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .background(color)
    }
}
