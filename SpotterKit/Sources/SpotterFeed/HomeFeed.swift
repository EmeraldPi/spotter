import SpotterModels

public struct HomeFeed: Equatable, Sendable {
    public let featured: [Game]
    public let rows: [LeagueRow]
    public let availableSports: [Sport]

    public init(featured: [Game], rows: [LeagueRow], availableSports: [Sport]) {
        self.featured = featured
        self.rows = rows
        self.availableSports = availableSports
    }

    public var isEmpty: Bool { featured.isEmpty && rows.isEmpty }

    public static let empty = HomeFeed(featured: [], rows: [], availableSports: [])
}
