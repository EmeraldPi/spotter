/// A deterministic playback scene for DEBUG demos and screenshots. Pure values: never a URL or credential.
enum PlaybackDemoScenario: String, CaseIterable, Equatable {
    case single
    case reconnecting
    case error
    case connectionLimit = "connection-limit"
    case replacement
    /// Two subtitle and two audio tracks plus media facts, so both pickers and the info sheet have content.
    case tracks
    /// An AirPlay receiver holds the sound while the picture stays on the phone and cannot move (sound only).
    case airplayLocal = "airplay-local"
    /// An AirPlay receiver holds the sound and the picture can move; it moves by itself and the notice clears.
    case airplayMovable = "airplay-movable"
}
