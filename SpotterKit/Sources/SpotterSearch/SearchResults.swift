import SpotterModels

/// Bounded, memory-only search output. The `hasMore…` flags say a section was cut at its cap.
public struct SearchResults: Sendable, Equatable {
    public let teams: [TeamSearchResult]
    public let games: [Game]
    public let channels: [ChannelSearchResult]
    public let hasMoreTeams: Bool
    public let hasMoreGames: Bool
    public let hasMoreChannels: Bool

    public static let empty = SearchResults()

    public init(
        teams: [TeamSearchResult] = [], games: [Game] = [], channels: [ChannelSearchResult] = [],
        hasMoreTeams: Bool = false, hasMoreGames: Bool = false, hasMoreChannels: Bool = false
    ) {
        self.teams = teams
        self.games = games
        self.channels = channels
        self.hasMoreTeams = hasMoreTeams
        self.hasMoreGames = hasMoreGames
        self.hasMoreChannels = hasMoreChannels
    }
}
