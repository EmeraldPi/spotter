public struct GameMatches: Sendable, Hashable {
    public let gameID: String
    public let national: [StreamMatch]
    public let local: [StreamMatch]
    public let guide: [StreamMatch]
    public let name: [StreamMatch]

    public init(gameID: String, national: [StreamMatch], local: [StreamMatch], guide: [StreamMatch], name: [StreamMatch]) {
        self.gameID = gameID
        self.national = national
        self.local = local
        self.guide = guide
        self.name = name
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

    /// First of broadcast (see its order), guide, name.
    public var best: StreamMatch? {
        broadcast.first ?? guide.first ?? name.first
    }

    /// Broadcast → Guide → Name.
    public var firstNonEmptyKind: MatchKind? {
        MatchKind.allCases.first { !list($0).isEmpty }
    }

    /// Distinct channels across all lists.
    public var streamCount: Int {
        Set((national + local + guide + name).map(\.id)).count
    }
}
