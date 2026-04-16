import AVFoundation
import AVKit
import SwiftUI

struct PlayerDetailView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(model.mediaSession?.displayName ?? "Preview")
                        .font(.title2.weight(.semibold))
                    Text("AVFoundation preview rebuilt from the merged edit decision list.")
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if let session = model.mediaSession {
                    Text("\(TimeFormatting.clockString(session.outputDuration)) output")
                        .font(.headline.monospacedDigit())
                }
            }

            PlayerView(player: model.player)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipShape(.rect(cornerRadius: 16))

            VStack(alignment: .leading, spacing: 8) {
                Text("Preview Summary")
                    .font(.headline)
                if let session = model.mediaSession {
                    HStack(spacing: 18) {
                        summaryItem("Source", TimeFormatting.clockString(session.sourceDuration))
                        summaryItem("Output", TimeFormatting.clockString(session.outputDuration))
                        summaryItem("Cuts", "\(model.editDecisionList.cutRegions.count)")
                    }
                } else {
                    Text("Import a video to generate a preview.")
                        .foregroundStyle(.secondary)
                }
            }
            .padding(14)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
        }
        .padding(20)
    }

    private func summaryItem(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.headline.monospacedDigit())
        }
    }
}

struct PlayerView: NSViewRepresentable {
    let player: AVPlayer

    func makeNSView(context: Context) -> AVPlayerView {
        let view = AVPlayerView()
        view.controlsStyle = .floating
        view.updatesNowPlayingInfoCenter = false
        view.player = player
        return view
    }

    func updateNSView(_ nsView: AVPlayerView, context: Context) {
        nsView.player = player
    }
}
