/// One channel matched to a game. `kind`, `network` and `programme` are the match reasons
/// (the design spec's `reasons`): which list matched, via which broadcast network, or via which guide programme.
/// There are no other reasons.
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
    /// Other lists holding this channel because they name both teams, in `MatchKind` order; never `kind`.
    public var alsoIn: [MatchKind]
    public var isPinned: Bool
    public let basis: MatchBasis

    /// Something ties this channel to this game beyond its network: the user's pin, a guide listing or a channel name
    /// with both teams. An unconfirmed broadcast match may be an affiliate showing another game.
    public var isConfirmed: Bool { isPinned || (kind != .broadcast && basis == .teams) || !alsoIn.isEmpty }

    public init(
        channel: Channel, sourceName: String, sourceOrder: Int, kind: MatchKind, score: Int, network: NetworkRef?,
        programme: Programme?, alsoIn: [MatchKind] = [], isPinned: Bool = false,
        basis: MatchBasis = .teams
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
        self.basis = basis
    }
}
