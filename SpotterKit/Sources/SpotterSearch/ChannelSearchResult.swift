import SpotterModels

public struct ChannelSearchResult: Sendable, Hashable, Identifiable {
    public let channel: Channel
    public let sourceName: String

    public var id: ChannelID { channel.id }

    public init(channel: Channel, sourceName: String) {
        self.channel = channel
        self.sourceName = sourceName
    }
}
