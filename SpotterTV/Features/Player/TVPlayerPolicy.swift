import Playback

/// The fixed choices of the TV single player.
enum TVPlayerPolicy {
    /// Tracks and media facts, without the iOS player's background playback, Now Playing or Picture in Picture.
    static let single = PlaybackSessionPolicy.mediaReporting

    /// How long the controls stay up after focus moves. nil leaves the current quiet window alone.
    enum Window: Equatable { case normal, menu }

    /// Removing the controls closes a menu that hangs from them, so a track button gets a long window. Focus leaves
    /// every control while its menu is open and comes back when it closes. Focus that is lost because the controls were
    /// removed must never reveal them again.
    static func window(from old: TVPlayerControls.Control?, to new: TVPlayerControls.Control?, isShown: Bool) -> Window? {
        guard let new else { return isShown && old?.opensMenu == true ? .menu : nil }
        return new.opensMenu && old != nil ? .menu : .normal
    }
}
