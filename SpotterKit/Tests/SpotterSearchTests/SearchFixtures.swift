import Foundation
import Matching
import SpotterModels

@testable import SpotterSearch

enum SearchFixtures {
    static let nba = League(id: "basketball/nba", sport: .basketball, slug: "nba", name: "NBA", abbreviation: "NBA")
    static let nhl = League(id: "hockey/nhl", sport: .hockey, slug: "nhl", name: "NHL", abbreviation: "NHL")

    static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    /// 2026-11-21 12:00 UTC.
    static let now = Date(timeIntervalSince1970: 1_795_262_400)

    static func hours(_ offset: Double) -> Date { now.addingTimeInterval(offset * 3600) }

    static func competitor(
        _ leagueID: String = "basketball/nba", id: String, name: String, short: String? = nil, abbr: String = "XXX",
        location: String? = nil
    ) -> Competitor {
        Competitor(
            key: TeamKey(leagueID: leagueID, teamID: id), displayName: name, shortName: short ?? name,
            abbreviation: abbr, location: location, colorHex: nil, alternateColorHex: nil, logoURL: nil,
            logoDarkURL: nil, score: nil, isHome: false)
    }

    static func game(
        id: String, league: League = nba, start: Date = hours(1), state: GameState = .scheduled, name: String? = nil,
        away: Competitor, home: Competitor
    ) -> Game {
        Game(
            id: id, league: league, startDate: start, name: name ?? "\(away.displayName) at \(home.displayName)",
            shortName: "\(away.abbreviation) @ \(home.abbreviation)",
            status: GameStatus(state: state, shortDetail: "", detail: ""), away: away, home: home, broadcasts: [])
    }

    static let sourceA = SourceID(rawValue: UUID(uuidString: "00000000-0000-0000-0000-00000000000A")!)
    static let sourceB = SourceID(rawValue: UUID(uuidString: "00000000-0000-0000-0000-00000000000B")!)

    static func channel(
        _ name: String, key: String? = nil, source: SourceID = sourceA, tvgName: String? = nil, group: String? = nil,
        url: String = "http://example.invalid/stream"
    ) -> Channel {
        Channel(
            id: ChannelID(sourceID: source, key: key ?? name), sourceID: source, name: name, normalizedName: name,
            tvgName: tvgName, group: group, streamURL: URL(string: url)!)
    }

    static func content(
        _ source: SourceID = sourceA, name: String = "Source", order: Int = 0, channels: [Channel],
        programmes: [Programme] = []
    ) -> SourceContent {
        SourceContent(
            sourceID: source, sourceName: name, order: order, channels: channels, guideChannelIDs: [],
            programmes: programmes)
    }

    static func snapshot(_ sources: [SourceContent], games: [Game] = [], revision: Int = 1) -> SearchSnapshot {
        SearchSnapshot(games: games, sources: sources, revision: revision)
    }

    static func channelNames(_ results: SearchResults) -> [String] { results.channels.map(\.channel.name) }
}
