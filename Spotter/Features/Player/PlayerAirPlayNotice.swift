import Playback
import SwiftUI

/// An inline capsule for the stays-local AirPlay states: sound is on a receiver while the picture is still here,
/// with "Show on AirPlay" while the picture can move. Shown whatever the chrome is doing, and announced once to
/// VoiceOver. The on-receiver message (the receiver shows the video) lives centered in the status overlay instead.
/// "Show on AirPlay" asks the engine to move the picture (it reloads internally).
struct PlayerAirPlayNotice: View {
    let controller: PlaybackController
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if let notice = PlayerAirPlayPlacement.inlineNotice(
            airPlay: controller.airPlay, movePending: controller.isReceiverMovePending,
            isExternalVideoActive: controller.isExternalVideoActive)
        {
            // Beside each other normally; stacked at accessibility sizes, where a side-by-side button breaks words.
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 12))
            layout {
                VStack(alignment: typeSize.isAccessibilitySize ? .center : .leading, spacing: 2) {
                    Text(notice.message)
                    if let hint = notice.hint { Text(hint).foregroundStyle(.white.opacity(0.8)) }
                }
                .font(.footnote)
                .foregroundStyle(.white)
                .fixedSize(horizontal: false, vertical: true)
                .multilineTextAlignment(typeSize.isAccessibilitySize ? .center : .leading)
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
            .background(.black.opacity(0.7), in: .rect(cornerRadius: 28))
            .padding(.horizontal)
            .accessibilityElement(children: .contain)
            .onAppear { AccessibilityNotification.Announcement([notice.message, notice.hint].compactMap { $0 }.joined(separator: " ")).post() }
            .onChange(of: notice.message) { AccessibilityNotification.Announcement(notice.message).post() }
        }
    }
}
