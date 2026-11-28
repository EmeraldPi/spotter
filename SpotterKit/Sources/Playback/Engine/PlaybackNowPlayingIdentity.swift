/// The only Now Playing text Spotter ever hands out: a safe game name or channel name, or a fixed fallback.
public struct PlaybackNowPlayingIdentity: Equatable, Sendable {
    public let title: String
    public let subtitle: String?

    public init(title: String, subtitle: String?) {
        self.title = title
        self.subtitle = subtitle
    }

    public static func make(for request: PlaybackRequest) -> PlaybackNowPlayingIdentity {
        let channelName = PlaybackDisplayText.safe(request.queue.current.channel.name)
        if let gameName = PlaybackDisplayText.safe(request.game?.name) {
            return PlaybackNowPlayingIdentity(title: gameName, subtitle: channelName)
        }
        return PlaybackNowPlayingIdentity(title: channelName ?? "Live stream", subtitle: nil)
    }
}
