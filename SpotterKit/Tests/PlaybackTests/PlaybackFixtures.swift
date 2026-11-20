import Foundation
import SpotterModels
@testable import Playback

enum PlaybackFixtures {
    static let sourceID = SourceID(rawValue: UUID(uuidString: "00000000-0000-0000-0000-0000000000A1")!)

    static func channel(_ key: String) -> Channel {
        Channel(
            id: ChannelID(sourceID: sourceID, key: key), sourceID: sourceID, name: key, normalizedName: key.lowercased(),
            streamURL: URL(string: "https://\(key).example.invalid/stream")!)
    }

    static func match(_ key: String, kind: MatchKind, order: Int = 0) -> StreamMatch {
        StreamMatch(
            channel: channel(key), sourceName: "Source", sourceOrder: order, kind: kind, score: 100, network: nil,
            programme: nil)
    }

    static func game(id: String = "1", homeScore: String? = nil) -> Game {
        let league = League(id: "basketball/nba", sport: .basketball, slug: "nba", name: "NBA", abbreviation: "NBA")
        func competitor(_ id: String, home: Bool) -> Competitor {
            Competitor(
                key: TeamKey(leagueID: league.id, teamID: id), displayName: "Team \(id)", shortName: id,
                abbreviation: id, location: nil, colorHex: nil, alternateColorHex: nil, logoURL: nil,
                logoDarkURL: nil, score: home ? homeScore : nil, isHome: home)
        }
        return Game(
            id: id, league: league, startDate: Date(timeIntervalSince1970: 0), name: "A at B", shortName: "A @ B",
            status: GameStatus(state: .scheduled, shortDetail: "7:00 PM", detail: "7:00 PM ET"),
            away: competitor("A", home: false), home: competitor("B", home: true), broadcasts: [])
    }

    static func candidate(_ key: String) -> PlaybackCandidate {
        PlaybackCandidate(channel: channel(key), sourceName: "Source")
    }

    static func id(_ key: String) -> ChannelID { ChannelID(sourceID: sourceID, key: key) }
}
