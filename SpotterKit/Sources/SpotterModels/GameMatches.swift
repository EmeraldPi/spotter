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

    public var broadcast: [StreamMatch] { national + local }

    public func list(_ kind: MatchKind) -> [StreamMatch] {
        switch kind {
        case .broadcast: broadcast
        case .guide: guide
        case .name: name
        }
    }

    /// First of national, local, guide, name.
    public var best: StreamMatch? {
        national.first ?? local.first ?? guide.first ?? name.first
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
