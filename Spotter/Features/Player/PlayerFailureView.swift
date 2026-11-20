import Playback
import SwiftUI

/// The inline failure message with Retry and, when a ranked successor exists, "Try next stream".
struct PlayerFailureView: View {
    let controller: PlaybackController
    @Environment(PlaybackCoordinator.self) private var coordinator

    var body: some View {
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
