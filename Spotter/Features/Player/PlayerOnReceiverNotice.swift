import SwiftUI

/// The centered on-receiver message: the AirPlay receiver shows the video, so the local surface is blank. Lives in
/// the always-visible status overlay (never the fading controls) and is announced once to VoiceOver; the overlay
/// swallows its taps. Uncapped Dynamic Type (there is no button to stack). Receiver-neutral: the receiver may be a
/// TV, a speaker or a HomePod, so it says AirPlay, never TV.
struct PlayerOnReceiverNotice: View {
    let message: String

    var body: some View {
        Text(message)
            .font(.headline)
            .foregroundStyle(.white)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(.black.opacity(0.7), in: .rect(cornerRadius: 28))
            .padding(.horizontal)
            .accessibilityIdentifier("on-receiver-notice")
            .accessibilityElement(children: .contain)
            .onAppear { AccessibilityNotification.Announcement(message).post() }
            .onChange(of: message) { AccessibilityNotification.Announcement(message).post() }
    }
}
