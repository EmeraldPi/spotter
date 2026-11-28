/// The only Now Playing text Spotter ever hands out: a safe game name or channel name, or a fixed fallback.
public struct PlaybackNowPlayingIdentity: Equatable, Sendable {
    public let title: String
    public let subtitle: String?

    public init(title: String, subtitle: String?) {
        self.title = title
        self.subtitle = subtitle
    }

    public static func make(for request: PlaybackRequest) -> PlaybackNowPlayingIdentity {
        // Every channel in the queue can be the one that plays next, so all of their URL credentials count.
        let secrets = ([request.queue.current] + request.queue.remainingCandidates)
            .flatMap { PlaybackDisplayText.secrets(in: $0.channel.streamURL) }
        let channelName = PlaybackDisplayText.safe(request.queue.current.channel.name, knownSecrets: secrets)
        if let gameName = PlaybackDisplayText.safe(request.game?.name, knownSecrets: secrets) {
            return PlaybackNowPlayingIdentity(title: gameName, subtitle: channelName)
        }
        return PlaybackNowPlayingIdentity(title: channelName ?? "Live stream", subtitle: nil)
    }
}
