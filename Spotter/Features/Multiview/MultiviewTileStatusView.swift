import Playback
import SwiftUI

/// Per-tile loading/reconnecting messages and, after a failure, Retry and Next. Buttons sit above the tile's tap.
struct MultiviewTileStatusView: View {
    let tileID: UUID
    let controller: PlaybackController
    @Environment(PlaybackCoordinator.self) private var coordinator

    var body: some View {
        VStack(spacing: 8) {
            switch controller.status {
            case .loading:
                ProgressView()
            case .rebuffering:
                ProgressView()
            case .reconnecting:
                ProgressView()
                Text(controller.recoveryMessage ?? "Reconnecting…").font(.caption)
            case .failed:
                Text(controller.problem?.message ?? PlaybackProblem.unsupported.message)
                    .font(.caption.weight(.semibold))
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
                HStack(spacing: 8) {
                    if controller.canStartCurrentCandidate {
                        Button("Retry", systemImage: "arrow.clockwise") {
                            let id = tileID
                            Task { await coordinator.retry(tileID: id) }
                        }
                    }
                    if coordinator.multiview.hasNextStream(tileID: tileID) {
                        Button("Next", systemImage: "forward.end") {
                            let id = tileID
                            Task { await coordinator.tryNext(tileID: id) }
                        }
                    }
                }
                .buttonStyle(.glass)
                .controlSize(.small)
            case .ended:
                Text("This stream has ended.").font(.caption)
            case .idle, .playing, .paused:
                EmptyView()
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .foregroundStyle(.white)
        .tint(.white)
        .padding(8)
    }
}
