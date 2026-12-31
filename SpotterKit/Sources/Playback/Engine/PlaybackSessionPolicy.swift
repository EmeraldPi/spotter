/// Which player-essentials features an engine's session carries. `.standard` reproduces today's foreground-only
/// behaviour exactly (Multiview tiles). `.mediaReporting` is `.standard` plus the track lists and media facts (the tvOS
/// single player). `.pictureInPicture` carries everything (the iOS single player).
public enum PlaybackSessionPolicy: Sendable, Equatable {
    case standard
    case mediaReporting
    case pictureInPicture

    /// Whether the engine's tracks and media facts reach the controller.
    var reportsMedia: Bool { self != .standard }
}
