import Playback

/// The copy for the "picture stays on this device" notice. Receiver-neutral: the receiver may be a TV, a speaker or a
/// HomePod, so it says AirPlay, never TV. Pure, so the wording and the action's availability are
/// testable without a view.
struct AirPlayNoticePresentation: Equatable {
    let message: String
    /// Non-nil only while the engine says the picture could move to the receiver.
    let actionTitle: String?

    static func make(_ state: PlaybackAirPlayState) -> AirPlayNoticePresentation? {
        guard state.pictureStaysLocal else { return nil }
        if state.pictureCanMoveToReceiver {
            return AirPlayNoticePresentation(
                message: "Sound is playing through AirPlay. The picture stays on this device.", actionTitle: "Show on AirPlay")
        }
        return AirPlayNoticePresentation(
            message: "Sound is playing through AirPlay. This stream's picture can't be shown there.", actionTitle: nil)
    }
}
