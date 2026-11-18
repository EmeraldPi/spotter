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
