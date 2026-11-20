public struct StreamMatch: Identifiable, Sendable, Hashable {
    public var id: ChannelID { channel.id }
    public let channel: Channel
    public let sourceName: String
    public let sourceOrder: Int
    public let kind: MatchKind
    public let score: Int
    /// Set on broadcast matches.
    public let network: NetworkRef?
    /// Set on guide matches.
    public let programme: Programme?
    /// Other lists holding this channel, in `MatchKind` order; never `kind`.
    public var alsoIn: [MatchKind]
    public var isPinned: Bool

    public init(
        channel: Channel, sourceName: String, sourceOrder: Int, kind: MatchKind, score: Int, network: NetworkRef?,
        programme: Programme?, alsoIn: [MatchKind] = [], isPinned: Bool = false
    ) {
        self.channel = channel
        self.sourceName = sourceName
        self.sourceOrder = sourceOrder
        self.kind = kind
        self.score = score
        self.network = network
        self.programme = programme
        self.alsoIn = alsoIn
        self.isPinned = isPinned
    }
}
