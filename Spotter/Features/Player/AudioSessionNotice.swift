import SwiftUI

/// Shows the fixed, safe audio-session failure message while the coordinator reports one. Hidden otherwise.
struct AudioSessionNotice: View {
    @Environment(PlaybackCoordinator.self) private var coordinator

    var body: some View {
        if let message = coordinator.audioSessionMessage {
            Label(message, systemImage: "speaker.slash")
                .font(.footnote)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .glassEffect(.regular, in: .capsule)
                // Clear of the Dynamic Island / side insets in landscape.
                .safeAreaPadding(.horizontal, 16)
                .accessibilityIdentifier("audio-session-notice")
        }
    }
}
