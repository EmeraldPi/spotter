/// A lock-screen or Control Center command Spotter acts on. Live playback has no skip, seek or track commands.
public enum PlaybackRemoteCommand: Sendable, Equatable {
    case play
    case pause
    case togglePlayPause
    case unsupported
}
