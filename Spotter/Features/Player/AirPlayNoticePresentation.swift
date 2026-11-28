import Playback

/// The copy for the "picture stays on this device" notice. Pure, so the wording and the action's availability are
/// testable without a view.
struct AirPlayNoticePresentation: Equatable {
    let message: String
    /// Non-nil only while the engine says the picture could move to the receiver.
    let actionTitle: String?

    static func make(_ state: PlaybackAirPlayState) -> AirPlayNoticePresentation? {
        guard state.pictureStaysLocal else { return nil }
        if state.pictureCanMoveToReceiver {
            return AirPlayNoticePresentation(
                message: "Sound is playing on your TV. The picture stays on this device.", actionTitle: "Show on TV")
        }
        return AirPlayNoticePresentation(
            message: "Sound is playing on your TV. This stream's picture can't be shown on it.", actionTitle: nil)
    }
}
