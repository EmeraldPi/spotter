import Playback
import SwiftUI

/// Non-blocking status over the video: loading/reconnecting messages, the live-resume notice, and inline recovery
/// actions after a failure. Never an alert; the controls stay reachable underneath.
struct PlayerStatusOverlay: View {
    let controller: PlaybackController
    @Environment(PlaybackCoordinator.self) private var coordinator

    var body: some View {
        VStack(spacing: 12) {
            switch controller.status {
            case .loading:
                ProgressView("Loading…")
            case .rebuffering:
                ProgressView("Buffering…")
            case .reconnecting:
                ProgressView(controller.recoveryMessage ?? "Reconnecting…")
            case .failed:
                failure
            case .ended:
                Text("This stream has ended.").font(.headline)
            case .idle, .playing, .paused:
                EmptyView()
            }
            if let notice = controller.notice {
                Text(notice)
                    .font(.footnote)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .glassEffect(.regular, in: .capsule)
            }
        }
        .foregroundStyle(.white)
        .tint(.white)
        .multilineTextAlignment(.center)
        .padding()
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder
    private var failure: some View {
        VStack(spacing: 12) {
            Text(controller.problem?.message ?? PlaybackProblem.unsupported.message)
                .font(.headline)
            HStack(spacing: 12) {
                if controller.canStartCurrentCandidate {
                    Button("Retry", systemImage: "arrow.clockwise") {
                        let id = controller.id
                        Task { await coordinator.retry(singleID: id) }
                    }
                }
                if controller.hasNextStream {
                    Button("Try next stream", systemImage: "forward.end") {
                        let id = controller.id
                        Task { await coordinator.tryNext(singleID: id) }
                    }
                }
            }
            .buttonStyle(.glass)
            .controlSize(.large)
        }
    }
}
