/// What an engine driver reports. Deliberately carries no raw message or URL payload.
public enum PlaybackEngineEvent: Sendable {
    case status(PlaybackStatus)
    case failed(PlaybackProblem)
    case liveSourceReset
    case liveResumeClamped
}
