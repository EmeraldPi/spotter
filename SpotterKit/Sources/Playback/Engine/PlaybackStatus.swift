/// What a viewer should see for a stream. Derived from the engine's motion-tracking phase, never its raw text.
public enum PlaybackStatus: Sendable, Equatable {
    case idle
    case loading
    case playing
    case paused
    case rebuffering
    case reconnecting
    case ended
    case failed
}
