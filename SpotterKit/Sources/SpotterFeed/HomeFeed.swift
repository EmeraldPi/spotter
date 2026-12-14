import SpotterModels

public struct HomeFeed: Equatable, Sendable {
    public let featured: [Game]
    public let rows: [LeagueRow]
    public let availableSports: [Sport]
    /// Games whose live coverage went unverified through repeated completed poll misses. They keep their
    /// cards and scores but lose live treatment (badge/clock, live Featured priority, live-only filter).
    public let staleLiveGameIDs: Set<String>

    public init(featured: [Game], rows: [LeagueRow], availableSports: [Sport], staleLiveGameIDs: Set<String> = []) {
        self.featured = featured
        self.rows = rows
        self.availableSports = availableSports
        self.staleLiveGameIDs = staleLiveGameIDs
    }

    public var isEmpty: Bool { featured.isEmpty && rows.isEmpty }

    public static let empty = HomeFeed(featured: [], rows: [], availableSports: [])
}
