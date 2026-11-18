import SpotterModels

public struct LeagueQuery: Sendable, Hashable {
    public let sport: Sport
    /// `nil` = sport-wide discovery.
    public let leagueSlug: String?
    public let endpoint: ScheduleEndpoint
    public let dates: QueryDates
    public let groups: String?

    public init(
        sport: Sport, leagueSlug: String?, endpoint: ScheduleEndpoint = .header, dates: QueryDates = .range,
        groups: String? = nil
    ) {
        self.sport = sport
        self.leagueSlug = leagueSlug
        self.endpoint = endpoint
        self.dates = dates
        self.groups = groups
    }
}
