import AetherEngine

/// Pure mapping from the engine's motion-tracking phase to viewer-facing status.
enum PlaybackPhaseMapping {
    static func status(_ phase: PlaybackPhase) -> PlaybackStatus {
        switch phase {
        case .idle: .idle
        case .loading: .loading
        case .playing: .playing
        case .paused: .paused
        case .ended: .ended
        case .rebuffering, .seeking: .rebuffering
        case .stalled(let reconnecting): reconnecting ? .reconnecting : .rebuffering
        case .error: .failed  // the associated text is deliberately dropped
        }
    }
}
