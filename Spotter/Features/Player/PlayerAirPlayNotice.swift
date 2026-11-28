import Playback
import SwiftUI

/// An inline capsule: sound is on a TV, the picture is still here. Shown whatever the chrome is doing, and
/// announced once to VoiceOver. "Show on TV" asks the engine to move the picture (it reloads internally).
struct PlayerAirPlayNotice: View {
    let controller: PlaybackController

    var body: some View {
        if let notice = AirPlayNoticePresentation.make(controller.airPlay) {
            HStack(spacing: 12) {
                Text(notice.message)
                    .font(.footnote)
                    .foregroundStyle(.white)
                    .fixedSize(horizontal: false, vertical: true)
                if let actionTitle = notice.actionTitle {
                    Button(actionTitle) { controller.showVideoOnReceiver() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        // A small control still gets a full-size touch target.
                        .frame(minHeight: 44)
                        .contentShape(.rect)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(.black.opacity(0.7), in: .capsule)
            .padding(.horizontal)
            .accessibilityElement(children: .contain)
            .onAppear { AccessibilityNotification.Announcement(notice.message).post() }
            .onChange(of: notice.message) { AccessibilityNotification.Announcement(notice.message).post() }
        }
    }
}
