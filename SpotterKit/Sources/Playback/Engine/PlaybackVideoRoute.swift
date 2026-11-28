/// Which pipeline serves the picture, a typed engine fact.
public enum PlaybackVideoRoute: Sendable, Equatable {
    case none, remoteBypass, loopback, software, audio
}
