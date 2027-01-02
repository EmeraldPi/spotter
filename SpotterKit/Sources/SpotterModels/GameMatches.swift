public struct GameMatches: Sendable, Hashable {
    public let gameID: String
    public let national: [StreamMatch]
    public let local: [StreamMatch]
    public let guide: [StreamMatch]
    public let name: [StreamMatch]
    /// Tennis channels that don't say which match they show. Offered apart from the lists: never counted, and never
    /// picked by Watch.
    public let tennisChannels: [StreamMatch]

    public init(
        gameID: String, national: [StreamMatch], local: [StreamMatch], guide: [StreamMatch], name: [StreamMatch],
        tennisChannels: [StreamMatch] = []
    ) {
        self.gameID = gameID
        self.national = national
        self.local = local
        self.guide = guide
        self.name = name
        self.tennisChannels = tennisChannels
    }

    public static func empty(gameID: String) -> GameMatches {
        GameMatches(gameID: gameID, national: [], local: [], guide: [], name: [])
    }

    /// Pinned, then confirmed, then the rest; national before local within each. Watch and its backups use this order.
    public var broadcast: [StreamMatch] {
        let all = national + local
        return all.filter(\.isPinned) + all.filter { !$0.isPinned && $0.isConfirmed } + all.filter { !$0.isConfirmed }
    }

    public func list(_ kind: MatchKind) -> [StreamMatch] {
        switch kind {
        case .broadcast: broadcast
        case .guide: guide
        case .name: name
        }
    }

    /// First match of `firstNonEmptyKind`.
    public var best: StreamMatch? {
        firstNonEmptyKind.flatMap { list($0).first }
    }

    /// Broadcast → Guide → Name; a list holding only tournament matches comes after any that names both players.
    public var firstNonEmptyKind: MatchKind? {
        MatchKind.allCases.first { list($0).contains { $0.basis == .teams } }
            ?? MatchKind.allCases.first { !list($0).isEmpty }
    }

    /// Nothing to offer, not even a tennis channel.
    public var isEmpty: Bool { streamCount == 0 && tennisChannels.isEmpty }

    /// Distinct channels across all lists.
    public var streamCount: Int {
        Set((national + local + guide + name).map(\.id)).count
    }
}
