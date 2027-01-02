import Foundation
import SpotterModels
import Testing

@testable import ESPNClient

@Suite struct ESPNHeaderDecoderTests {
    @Test func decodesNBAFixture() throws {
        let games = try ESPNHeaderDecoder.decode(loadFixture("header-nba"))
        #expect(!games.isEmpty)
        #expect(games.allSatisfy { $0.league.id == "basketball/nba" })
        #expect(games.contains { !$0.broadcasts.isEmpty })
        #expect(games.allSatisfy { $0.home.isHome && !$0.away.isHome })
    }

    @Test func decodesOtherHeaderFixtures() throws {
        for name in ["header-nfl", "header-mcbb-groups50", "header-tennis-day", "header-mma-discovery"] {
            let games = try ESPNHeaderDecoder.decode(loadFixture(name))
            #expect(!games.isEmpty, "\(name)")
        }
    }

    @Test(arguments: [("header-soccer-discovery", "soccer/"), ("header-hockey-discovery", "hockey/")])
    func decodesDiscoveryAcrossLeagues(name: String, prefix: String) throws {
        let games = try ESPNHeaderDecoder.decode(loadFixture(name))
        let ids = Set(games.map { $0.league.id })
        #expect(ids.count >= 2)
        #expect(ids.allSatisfy { $0.hasPrefix(prefix) })
    }

    @Test func idleSportWithoutLeaguesKeyIsEmpty() throws {
        let json = #"{"sports":[{"id":"3301","name":"MMA","slug":"mma"}]}"#
        #expect(try ESPNHeaderDecoder.decode(Data(json.utf8)).isEmpty)
    }

    @Test func unknownSportIsSkipped() throws {
        let json = #"{"sports":[{"slug":"cricket","leagues":[{"slug":"x","name":"X","abbreviation":"X","events":[]}]}]}"#
        #expect(try ESPNHeaderDecoder.decode(Data(json.utf8)).isEmpty)
    }

    @Test func edgeCases() throws {
        let games = try ESPNHeaderDecoder.decode(loadFixture("header-edge-cases"))
        func game(_ id: String) -> Game? { games.first { $0.id == id } }

        let a = try #require(game("1001"))
        #expect(a.broadcasts == [])
        #expect(a.home.score == nil)
        #expect(a.home.logoURL == nil)
        #expect(a.home.colorHex == nil)

        #expect(try #require(game("1002")).broadcasts == [])
        #expect(try #require(game("1003")).status.state == .unknown)
        #expect(game("1004") == nil)
        #expect(game("1005") != nil)
        #expect(try #require(game("1005")).home.key.teamID == "9")

        let f = try #require(game("1006"))
        #expect(f.startDate == Date(timeIntervalSince1970: 1_794_963_600))  // 2026-11-18T01:00:00Z

        #expect(games.filter { $0.id == "1007" }.count == 1)
        let g = try #require(game("1007"))
        #expect(g.startDate == Date(timeIntervalSince1970: 1_794_963_600 + 3600))  // earliest row, 02:00Z
        #expect(g.home.key.teamID == "15")  // last row's competitors
        #expect(g.away.key.teamID == "14")
        #expect(g.name == "Card name")

        let h = try #require(game("1008"))
        #expect(h.broadcasts.first?.medium == .web)
        #expect(h.broadcasts.first?.isNational == true)
        #expect(h.league.id == "basketball/nba")
    }

    @Test func ufcCardUsesMainEventCompetitorsAndEarliestStart() throws {
        let games = try ESPNHeaderDecoder.decode(loadFixture("header-mma-discovery"))
        #expect(games.count == 1)
        let game = try #require(games.first)
        #expect(game.league.id == "mma/ufc")
        #expect(game.home.displayName == "Jiří Procházka")
        #expect(game.away.displayName == "Navajo Stirling")
        #expect(game.startDate == ESPNDateParser.parse("2026-11-21T15:00:00Z"))
    }

    private static func row(
        id: String, competition: String?, date: String, away: String, home: String
    ) -> String {
        let comp = competition.map { #""competitionId":"\#($0)","# } ?? ""
        return """
            {"id":"\(id)",\(comp)"date":"\(date)","name":"\(away) vs \(home)","status":"pre","competitors":[
            {"id":"\(away.hashValue & 0xFFFF)","homeAway":"away","name":"\(away)","displayName":"\(away)"},
            {"id":"\(home.hashValue & 0xFFFF)","homeAway":"home","name":"\(home)","displayName":"\(home)"}]}
            """
    }

    private static func decode(sport: String, league: String, rows: [String]) throws -> [Game] {
        let json = """
            {"sports":[{"slug":"\(sport)","leagues":[{"slug":"\(league)","name":"L","abbreviation":"L","events":[
            \(rows.joined(separator: ","))]}]}]}
            """
        return try ESPNHeaderDecoder.decode(Data(json.utf8))
    }

    @Test func tennisMatchesSharingAnEventIdStaySeparate() throws {
        let games = try Self.decode(
            sport: "tennis", league: "atp",
            rows: [
                Self.row(id: "339-2026", competition: "187521", date: "2026-11-20T10:40:00Z", away: "Aa", home: "Bb"),
                Self.row(id: "339-2026", competition: "187522", date: "2026-11-20T13:10:00Z", away: "Cc", home: "Dd"),
                Self.row(id: "339-2026", competition: "187523", date: "2026-11-20T17:00:00Z", away: "Ee", home: "Ff"),
                Self.row(id: "339-2026", competition: "187513", date: "2026-11-20T19:30:00Z", away: "Tiafoe", home: "Medvedev"),
            ])
        #expect(games.map(\.id) == ["339-2026~187521", "339-2026~187522", "339-2026~187523", "339-2026~187513"])
        #expect(games.map(\.startDate) == [
            "2026-11-20T10:40:00Z", "2026-11-20T13:10:00Z", "2026-11-20T17:00:00Z", "2026-11-20T19:30:00Z",
        ].compactMap(ESPNDateParser.parse))
        let last = try #require(games.last)
        #expect(last.away.displayName == "Tiafoe")
        #expect(last.home.displayName == "Medvedev")
        #expect(games[0].away.displayName == "Aa")
    }

    /// ESPN's sport-wide tennis response files every match under ATP; only `competitionType` names the tour.
    private static let mixedTours = """
        {"sports":[{"slug":"tennis","leagues":[{"slug":"atp","name":"ATP","abbreviation":"ATP","events":[
        \(["mens-singles", "womens-singles", "womens-doubles", "mixed-doubles"].enumerated().map { index, type in
            """
            {"id":"970-2027","competitionId":"\(index)","date":"2027-01-02T00:05:00Z","name":"Brisbane","status":"pre",
            "competitionType":{"slug":"\(type)"},"competitors":[
            {"id":"1\(index)","homeAway":"away","displayName":"A"},{"id":"2\(index)","homeAway":"home","displayName":"B"}]}
            """
        }.joined(separator: ","))]}]}]}
        """

    @Test func womensTennisMatchesAreFiledUnderWTA() throws {
        let data = Data(Self.mixedTours.utf8)
        for games in [try ESPNHeaderDecoder.decode(data), try ESPNPersonalizedDecoder.decode(data, sport: .tennis)] {
            #expect(games.map(\.league.id) == ["tennis/atp", "tennis/wta", "tennis/wta", "tennis/atp"])
            #expect(games.map(\.league.abbreviation) == ["ATP", "WTA", "WTA", "ATP"])
            #expect(games.allSatisfy { $0.home.key.leagueID == $0.league.id && $0.away.key.leagueID == $0.league.id })
        }
    }

    @Test func mmaCardStillMerges() throws {
        let games = try Self.decode(
            sport: "mma", league: "ufc",
            rows: [
                Self.row(id: "600", competition: "1", date: "2026-11-21T15:00:00Z", away: "Pa", home: "Pb"),
                Self.row(id: "600", competition: "2", date: "2026-11-22T01:00:00Z", away: "Main1", home: "Main2"),
            ])
        #expect(games.count == 1)
        let game = try #require(games.first)
        #expect(game.id == "600")
        #expect(game.startDate == ESPNDateParser.parse("2026-11-21T15:00:00Z"))
        #expect(game.home.displayName == "Main2")
    }

    @Test func tennisRowWithoutCompetitionIdFallsBackToEventId() throws {
        let games = try Self.decode(
            sport: "tennis", league: "atp",
            rows: [
                Self.row(id: "339-2026", competition: nil, date: "2026-11-20T10:40:00Z", away: "Aa", home: "Bb"),
                Self.row(id: "339-2026", competition: "187513", date: "2026-11-20T19:30:00Z", away: "Cc", home: "Dd"),
            ])
        #expect(games.map(\.id) == ["339-2026", "339-2026~187513"])
    }

    @Test func malformedEventDoesNotDropNeighbours() throws {
        let good = #"[{"id":"1","homeAway":"away","name":"A"},{"id":"2","homeAway":"home","name":"B"}]"#
        func event(_ id: String, extra: String = "") -> String {
            """
            {"id":"\(id)","date":"2026-11-18T00:00:00Z","name":"n","status":"pre"\(extra),"competitors":\(good)}
            """
        }
        let json = """
        {"sports":[{"slug":"basketball","leagues":[{"slug":"nba","name":"NBA","abbreviation":"NBA","events":[
        \(event("1")), \(event("2", extra: #","fullStatus":"broken""#)), \(event("3"))]}]}]}
        """
        let games = try ESPNHeaderDecoder.decode(Data(json.utf8))
        #expect(games.map { $0.id } == ["1", "3"])
    }

    @Test func errorBodyThrowsBadResponse() {
        let body = Data(#"{"code":400,"message":"x"}"#.utf8)
        #expect(throws: ESPNError.badResponse) { try ESPNHeaderDecoder.decode(body) }
        #expect(throws: ESPNError.badResponse) { try ESPNHeaderDecoder.decode(Data("[]".utf8)) }
    }
}
