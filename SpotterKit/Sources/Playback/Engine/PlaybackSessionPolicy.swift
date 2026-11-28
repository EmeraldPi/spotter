/// Which player-essentials features an engine's session carries. `.standard` reproduces today's foreground-only
/// behaviour exactly; only the iOS coordinator's single player is `.pictureInPicture`.
public enum PlaybackSessionPolicy: Sendable, Equatable {
    case standard
    case pictureInPicture
}
