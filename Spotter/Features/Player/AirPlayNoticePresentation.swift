import Playback

/// The copy for the AirPlay notices: the "picture stays on this device" states and the "picture is on
/// the receiver" state. Receiver-neutral: the receiver may be a TV, a speaker or a HomePod, so it says AirPlay,
/// never TV. Pure, so the wording and the action's availability are testable without a view.
struct AirPlayNoticePresentation: Equatable {
    let message: String
    /// A second line pointing at the system fallback when this stream's video cannot move.
    let hint: String?
    /// Non-nil only while the picture can move AND no automatic move is pending.
    let actionTitle: String?

    static func make(
        _ state: PlaybackAirPlayState, movePending: Bool = false, externalVideoActive: Bool = false
    ) -> AirPlayNoticePresentation? {
        // The receiver holds the picture: the local surface is blank, so say where it went. This is the ground
        // truth the viewer sees, so it wins over the capability flags (a stale movable report must not offer a move
        // that already happened).
        if externalVideoActive {
            return AirPlayNoticePresentation(message: "This video is playing on AirPlay.", hint: nil, actionTitle: nil)
        }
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
