import SpotterModels

/// One channel that can be played, with the name of the source it came from.
/// Memory-only: the channel carries a secret-bearing stream URL, so this type is deliberately not
/// `Codable` and has no textual description.
public struct PlaybackCandidate: Sendable, Identifiable {
    public let channel: Channel
    public let sourceName: String
    public var id: ChannelID { channel.id }

    public init(channel: Channel, sourceName: String) {
        self.channel = channel
        self.sourceName = sourceName
    }
}
