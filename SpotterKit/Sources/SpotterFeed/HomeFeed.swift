import SpotterModels

public struct HomeFeed: Equatable, Sendable {
    public let featured: [Game]
    public let rows: [LeagueRow]
    public let availableSports: [Sport]
    /// Games whose live coverage went unverified through repeated completed poll misses. They keep their
    /// cards and scores but lose live treatment (badge/clock, live Featured priority, live-only filter).
    public let staleLiveGameIDs: Set<String>
    /// Stable IDs of the Featured heroes that need a targeted score refresh at the feed's `now` (#11):
    /// effectively live, update-delayed within the sport's validity ceiling, or scheduled with kickoff
    /// already arrived inside the trailing soon window. A subset of `featured` — narrower than
    /// `pollingGames`, which also carries Live-only recovery demand. Empty for a manually built feed.
    public let heroTargetIDs: Set<String>

    /// The Live filter can hide a delayed game, but must not stop its recovery polls.
    var recoveryGames: [Game] = []
    public var pollingGames: [Game] { featured + rows.flatMap(\.games) + recoveryGames }

    public init(
        featured: [Game], rows: [LeagueRow], availableSports: [Sport], staleLiveGameIDs: Set<String> = [],
        heroTargetIDs: Set<String> = []
    ) {
        self.featured = featured
        self.rows = rows
        self.availableSports = availableSports
        self.staleLiveGameIDs = staleLiveGameIDs
        self.heroTargetIDs = heroTargetIDs
    }

    public var isEmpty: Bool { featured.isEmpty && rows.isEmpty }

    public static let empty = HomeFeed(featured: [], rows: [], availableSports: [])
}
