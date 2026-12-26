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

    /// One-line title naming the matchup. Some ESPN feeds report a season or tournament name as the
    /// event name for every match (header soccer discovery, header tennis), which identifies no
    /// competitor; synthesize the matchup from the competitors in that case. `name` itself is left
    /// untouched for matching and merge semantics.
    public var matchupTitle: String {
        if identifiesCompetitors(name) { return name }
        guard !away.displayName.isEmpty, !home.displayName.isEmpty else { return name }
        return "\(away.displayName) at \(home.displayName)"
    }

    /// Short counterpart of `matchupTitle`, synthesized from competitor abbreviations when
    /// `shortName` names a season or tournament instead of the matchup.
    public var matchupShortTitle: String {
        if identifiesCompetitors(shortName) { return shortName }
        guard !away.abbreviation.isEmpty, !home.abbreviation.isEmpty else { return matchupTitle }
        return "\(away.abbreviation) @ \(home.abbreviation)"
    }

    /// Whether `title` shares a meaningful token with either competitor's names, so it can stand in
    /// for the matchup. A title with no usable competitor tokens to compare against is kept as-is.
    private func identifiesCompetitors(_ title: String) -> Bool {
        let titleTokens = Self.matchTokens(title)
        guard !titleTokens.isEmpty else { return false }
        let competitorTokens = Set(
            [away, home].flatMap { competitor in
                [competitor.displayName, competitor.shortName, competitor.abbreviation, competitor.location ?? ""]
                    .flatMap(Self.matchTokens)
            })
        guard !competitorTokens.isEmpty else { return true }
        return titleTokens.contains { competitorTokens.contains($0) }
    }

    private static func matchTokens(_ text: String) -> [String] {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { $0.count >= 2 && $0 != "at" && $0 != "vs" && $0 != "v" }
    }

    private func sortedBroadcasts(national: Bool) -> [Broadcast] {
        broadcasts.enumerated()
            .filter { $0.element.isNational == national }
            .sorted { ($0.element.priority, $0.offset) < ($1.element.priority, $1.offset) }
            .map(\.element)
    }
}
