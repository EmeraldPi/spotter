/// Audio-session events the app-side runtime reports to the playback layer.
enum PlaybackRuntimeEvent: Equatable, Sendable {
    case interruptionBegan
    case interruptionEnded(shouldResume: Bool)
    /// A private output (headphones, Bluetooth, AirPlay) went away; playback should pause.
    case privateRouteLost
    /// No AirPlay output was present before and one is now: a lifetime route gain. Arms receiver confirmation on the
    /// single player, but moves nothing by itself. The baseline snapshot in `startObserving()` never emits this.
    case airPlayRouteGained
    /// The set of AirPlay outputs changed (a receiver left or another took over): receiver consent no longer applies.
    case airPlayReceiverChanged
}
