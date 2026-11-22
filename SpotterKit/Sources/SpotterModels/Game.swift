import Foundation

public struct Game: Identifiable, Codable, Sendable, Hashable {
    /// ESPN event id; for tennis (one game per match) `eventID~competitionID`.
    public let id: String
    public let league: League
    public let startDate: Date
    public let name: String
    public let shortName: String
    public let status: GameStatus
    public let away: Competitor
    public let home: Competitor
    public let broadcasts: [Broadcast]

    public init(
        id: String, league: League, startDate: Date, name: String, shortName: String, status: GameStatus,
        away: Competitor, home: Competitor, broadcasts: [Broadcast]
    ) {
        self.id = id
        self.league = league
        self.startDate = startDate
        self.name = name
        self.shortName = shortName
        self.status = status
        self.away = away
        self.home = home
        self.broadcasts = broadcasts
    }

    /// Raw live state that has not outlived its sport's age ceiling at `now` (see `LiveGameValidity`).
    public func isLive(at now: Date) -> Bool { LiveGameValidity.isLive(self, at: now) }

    /// UI convenience; pure code must call `isLive(at:)`.
    public var isLive: Bool { isLive(at: .now) }

    /// National broadcasts, ascending by priority (stable for ties).
    public var nationalBroadcasts: [Broadcast] { sortedBroadcasts(national: true) }

    /// Non-national broadcasts, ascending by priority (stable for ties).
    public var localBroadcasts: [Broadcast] { sortedBroadcasts(national: false) }

    public func involves(_ key: TeamKey) -> Bool {
        home.key == key || away.key == key
    }

    private func sortedBroadcasts(national: Bool) -> [Broadcast] {
        broadcasts.enumerated()
            .filter { $0.element.isNational == national }
            .sorted { ($0.element.priority, $0.offset) < ($1.element.priority, $1.offset) }
            .map(\.element)
    }
}
