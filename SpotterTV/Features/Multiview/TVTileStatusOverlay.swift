import Playback
import SwiftUI

/// Per-tile loading / reconnecting / failure text. No buttons: Retry and Next are among
/// the tile's own controls.
struct TVTileStatusOverlay: View {
    let controller: PlaybackController

    var body: some View {
        VStack(spacing: 12) {
            switch controller.status {
            case .loading, .rebuffering:
                ProgressView()
            case .reconnecting:
                ProgressView()
                Text(controller.recoveryMessage ?? "Reconnecting…").font(.callout)
            case .failed:
                Text(controller.problem?.message ?? PlaybackProblem.unsupported.message)
                    .font(.callout.weight(.semibold))
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
            case .ended:
                Text("This stream has ended.").font(.callout)
            case .idle, .playing, .paused:
                EmptyView()
            }
        }
        .foregroundStyle(.white)
        .tint(.white)
        .padding(16)
    }
}
