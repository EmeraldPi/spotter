/// The user's chosen channel for a network within one source.
public struct NetworkPin: Codable, Sendable, Hashable {
    public let networkKey: String
    public let sourceID: SourceID
    public let channelID: ChannelID

    public init(networkKey: String, sourceID: SourceID, channelID: ChannelID) {
        self.networkKey = networkKey
        self.sourceID = sourceID
        self.channelID = channelID
    }
}
