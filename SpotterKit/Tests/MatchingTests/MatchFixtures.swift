import Foundation
import SpotterModels

enum Fixture {
    static let nba = League(id: "basketball/nba", sport: .basketball, slug: "nba", name: "NBA", abbreviation: "NBA")
    static let nfl = League(id: "football/nfl", sport: .football, slug: "nfl", name: "NFL", abbreviation: "NFL")
    static let mcbb = League(
        id: "basketball/mens-college-basketball", sport: .basketball, slug: "mens-college-basketball",
        name: "NCAA Men's Basketball", abbreviation: "NCAAM")
    static let cfb = League(
        id: "football/college-football", sport: .football, slug: "college-football", name: "NCAA Football",
        abbreviation: "NCAAF")
    static let epl = League(id: "soccer/eng.1", sport: .soccer, slug: "eng.1", name: "Premier League", abbreviation: "EPL")
    static let atp = League(id: "tennis/atp", sport: .tennis, slug: "atp", name: "ATP", abbreviation: "ATP")
    static let wnba = League(id: "basketball/wnba", sport: .basketball, slug: "wnba", name: "WNBA", abbreviation: "WNBA")
    static let sourceID = SourceID(rawValue: UUID(uuidString: "11111111-1111-1111-1111-111111111111")!)
    static let referenceDate = Date(timeIntervalSince1970: 1_800_000_000)
}

func league(_ slug: String = "nba", sport: Sport = .basketball, abbreviation: String = "NBA") -> League {
    League(id: "\(sport.rawValue)/\(slug)", sport: sport, slug: slug, name: abbreviation, abbreviation: abbreviation)
}

func competitor(
    _ displayName: String, shortName: String? = nil, abbreviation: String = "", location: String? = nil,
    id: String? = nil, isHome: Bool = false, league: League = Fixture.nba
) -> Competitor {
    Competitor(
        key: TeamKey(leagueID: league.id, teamID: id ?? displayName), displayName: displayName,
        shortName: shortName ?? displayName, abbreviation: abbreviation.isEmpty ? displayName : abbreviation,
        location: location, colorHex: nil, alternateColorHex: nil, logoURL: nil, logoDarkURL: nil, score: nil,
        isHome: isHome)
}

func game(
    id: String = "g1", league: League = Fixture.nba, start: Date = Fixture.referenceDate,
    state: GameState = .scheduled, away: Competitor, home: Competitor, broadcasts: [Broadcast] = []
) -> Game {
    Game(
        id: id, league: league, startDate: start, name: "\(away.displayName) at \(home.displayName)",
        shortName: "\(away.abbreviation) @ \(home.abbreviation)",
        status: GameStatus(state: state, shortDetail: "", detail: ""), away: away, home: home,
        broadcasts: broadcasts)
}

func channel(
    _ name: String, key: String? = nil, source: SourceID = Fixture.sourceID, group: String? = nil,
    quality: StreamQuality = .unknown, guideChannelID: String? = nil, tvgName: String? = nil
) -> Channel {
    Channel(
        id: ChannelID(sourceID: source, key: key ?? name), sourceID: source, name: name,
        normalizedName: name.lowercased(), tvgName: tvgName, group: group, quality: quality,
        streamURL: URL(string: "http://example.invalid/\(key ?? name)")!, guideChannelID: guideChannelID)
}

func broadcast(
    _ name: String, short: String? = nil, call: String? = nil, slug: String? = nil, medium: BroadcastMedium = .tv,
    national: Bool = true, priority: Int = 1
) -> Broadcast {
    Broadcast(
        name: name, shortName: short ?? name, callLetters: call, slug: slug, medium: medium, isNational: national,
        priority: priority)
}

func programme(
    _ title: String, guideChannelID: String = "guide1", start: Date = Fixture.referenceDate,
    duration: TimeInterval = 7200, subtitle: String? = nil, summary: String? = nil, categories: [String] = []
) -> Programme {
    Programme(
        guideChannelID: guideChannelID, start: start, stop: start.addingTimeInterval(duration), title: title,
        subtitle: subtitle, summary: summary, categories: categories)
}
