/// A deterministic playback scene for DEBUG demos and screenshots. Pure values: never a URL or credential.
enum PlaybackDemoScenario: String, CaseIterable, Equatable {
    case single
    case reconnecting
    case error
    case connectionLimit = "connection-limit"
    case replacement
}
