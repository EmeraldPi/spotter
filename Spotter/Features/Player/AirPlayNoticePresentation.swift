import Playback

/// The copy for the "picture stays on this device" notice. Receiver-neutral: the receiver may be a TV, a speaker or a
/// HomePod, so it says AirPlay, never TV. Pure, so the wording and the action's availability are
/// testable without a view.
struct AirPlayNoticePresentation: Equatable {
    let message: String
    /// A second line pointing at the system fallback when this stream's video cannot move.
    let hint: String?
    /// Non-nil only while the picture can move AND no automatic move is pending.
    let actionTitle: String?

    static func make(_ state: PlaybackAirPlayState, movePending: Bool = false) -> AirPlayNoticePresentation? {
        guard state.pictureStaysLocal else { return nil }
        if state.pictureCanMoveToReceiver {
            if movePending {
                return AirPlayNoticePresentation(message: "Moving the picture to AirPlay…", hint: nil, actionTitle: nil)
            }
            return AirPlayNoticePresentation(
                message: "Sound is playing through AirPlay. The picture stays on this device.", hint: nil,
                actionTitle: "Show on AirPlay")
        }
        return AirPlayNoticePresentation(
            message: "This stream's video can't play on AirPlay. Sound only.",
            hint: "Use Screen Mirroring in Control Center.", actionTitle: nil)
    }
}
