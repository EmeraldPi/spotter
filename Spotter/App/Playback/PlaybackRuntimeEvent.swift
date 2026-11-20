/// Audio-session events the app-side runtime reports to the playback layer.
enum PlaybackRuntimeEvent: Equatable, Sendable {
    case interruptionBegan
    case interruptionEnded(shouldResume: Bool)
    /// A private output (headphones, Bluetooth, AirPlay) went away; playback should pause.
    case privateRouteLost
}
