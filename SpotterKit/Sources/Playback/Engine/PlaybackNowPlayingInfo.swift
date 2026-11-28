/// The dictionary shape handed to Now Playing. Keys are pinned to `MPMediaItemPropertyTitle` and
/// `MPMediaItemPropertyArtist` by an app-side test (the kit imports no MediaPlayer).
public enum PlaybackNowPlayingInfo {
    public static func dictionary(for identity: PlaybackNowPlayingIdentity) -> [String: String] {
        ["title": identity.title, "artist": identity.subtitle ?? "Spotter"]
    }
}
