import Playback

/// Routes the AirPlay notices between their homes: the centered status overlay owns the on-receiver message (the
/// local surface is blank, so the message sits where the video was); the inline notice between the control rows
/// owns the stays-local states (they act beside the controls). Pure, so the split is testable without rendering a
/// view; at most one home shows a notice at a time.
enum PlayerAirPlayPlacement {
    /// The overlay's content: the on-receiver message only, never a stays-local state.
    static func overlayNotice(isExternalVideoActive: Bool) -> AirPlayNoticePresentation? {
        guard isExternalVideoActive else { return nil }
        return AirPlayNoticePresentation.make(.none, externalVideoActive: true)
    }

    /// The inline notice between the control rows: the stays-local states only, never the on-receiver message
    /// (the overlay owns that, so the two never duplicate).
    static func inlineNotice(
        airPlay: PlaybackAirPlayState, movePending: Bool, isExternalVideoActive: Bool
    ) -> AirPlayNoticePresentation? {
        guard !isExternalVideoActive else { return nil }
        return AirPlayNoticePresentation.make(airPlay, movePending: movePending)
    }
}
