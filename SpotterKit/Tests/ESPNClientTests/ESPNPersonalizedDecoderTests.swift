import Foundation
import SpotterModels
import Testing

@testable import ESPNClient

@Suite struct ESPNPersonalizedDecoderTests {
    private func soccer() throws -> [Game] {
        try ESPNPersonalizedDecoder.decode(loadFixture("personalized-soccer-mixed"), sport: .soccer)
    }

    @Test func mixedLeaguesKeepPayloadSlugsAndNames() throws {
        let games = try soccer()
        func game(_ id: String) throws -> Game { try #require(games.first { $0.id == id }) }

        let usl = try game("9001").league
        #expect(usl.id == "soccer/usa.usl.1")
        #expect(usl.name == "USL Championship")
        #expect(usl.abbreviation == "USLC")
        #expect(try game("9002").league.id == "soccer/eng.1")
        #expect(try game("9002").league.name == "English Premier League")
        #expect(try game("9007").league.id == "soccer/mex.1")
        #expect(try game("9007").league.name == "Liga MX")
        #expect(Set(games.map(\.league.id)) == ["soccer/usa.usl.1", "soccer/eng.1", "soccer/mex.1"])
        for game in games {
            #expect(game.home.key.leagueID == game.league.id)
            #expect(game.away.key.leagueID == game.league.id)
        }
        // single-competitor row and the unslugged league's row are dropped.
        #expect(Set(games.map(\.id)) == ["9001", "9002", "9003", "9004", "9005", "9007"])
    }

    @Test func flatCompetitorWithoutShortNameUsesShortDisplayName() throws {
        let games = try soccer()
        let first = try #require(games.first { $0.id == "9001" })
        // Listed away-first; home/away comes from `homeAway`.
        #expect(first.home.key.teamID == "11")
        #expect(first.home.displayName == "Harbor FC")
        #expect(first.home.shortName == "Harbor")
        #expect(first.home.location == "Harbor")
        #expect(first.home.colorHex == "aa0000")
        #expect(first.home.alternateColorHex == "000000")
        #expect(first.home.logoURL == URL(string: "https://example.invalid/logo/harbor.png"))
        #expect(first.home.logoDarkURL == URL(string: "https://example.invalid/logo/harbor-dark.png"))
        #expect(first.home.score == "0")
        #expect(first.home.isHome)

        #expect(first.away.key.teamID == "12")
        #expect(first.away.shortName == "SUM")  // no shortDisplayName: abbreviation
        #expect(first.away.colorHex == "0033aa")
        #expect(first.away.alternateColorHex == "ffffff")
        #expect(!first.away.isHome)

        let second = try #require(games.first { $0.id == "9002" })
        #expect(second.away.shortName == "Rivermouth")
        #expect(second.away.score == "1")
        #expect(second.home.score == "2")
    }

    @Test func statusPrefersFullStatusThenTopLevelString() throws {
        let games = try soccer()
        func status(_ id: String) throws -> GameStatus { try #require(games.first { $0.id == id }).status }

        #expect(try status("9001").state == .scheduled)
        #expect(try status("9001").shortDetail == "11/22 - 3:00 PM EST")
        #expect(try status("9002").state == .live)
        #expect(try status("9002").shortDetail == "67'")
        #expect(try status("9002").detail == "67' - 2nd Half")
        #expect(try status("9003").state == .final)
        #expect(try status("9004").state == .unknown)
        #expect(try status("9004").shortDetail == "")
        #expect(try status("9004").detail == "")
        // No fullStatus: top-level status and summary.
        #expect(try status("9005").state == .live)
        #expect(try status("9005").shortDetail == "Halftime")
        #expect(try status("9005").detail == "Halftime")
        // Nothing to say: empty, never invented.
        #expect(try status("9007").state == .scheduled)
    }

    @Test func richBroadcastsMapLikeHeader() throws {
        let broadcasts = #"""
            [{"name":"ESPN","shortName":"ESPN","callLetters":"ESPN","slug":"espn","type":"TV","isNational":true,"priority":1},
             {"name":"ESPN+","shortName":"ESPN+","slug":"espn-plus","type":"Streaming","isNational":false,"priority":2}]
            """#
        let competitors = #"""
            [{"id":"1","homeAway":"away","displayName":"A"},{"id":"2","homeAway":"home","displayName":"B"}]
            """#
        func body(_ league: String) -> Data {
            Data(
                #"{"sports":[{"slug":"soccer","leagues":[{"slug":"x","name":"X","events":[{"id":"1","date":"2026-11-22T20:00:00Z","broadcasts":\#(broadcasts),"competitors":\#(competitors)}]}]}]}"#
                    .utf8)
        }
        let header = try ESPNHeaderDecoder.decode(body("header"))
        let personalized = try ESPNPersonalizedDecoder.decode(body("personalized"), sport: .soccer)
        let mapped = try #require(personalized.first).broadcasts
        #expect(mapped == (try #require(header.first)).broadcasts)
        #expect(mapped.count == 2)
        #expect(mapped[0].medium == .tv)
        #expect(mapped[0].isNational)
        #expect(mapped[0].callLetters == "ESPN")
        #expect(mapped[1].medium == .streaming)
        #expect(!mapped[1].isNational)

        let fixtureGames = try soccer()
        #expect(try #require(fixtureGames.first { $0.id == "9001" }).broadcasts.map(\.name) == ["ESPN", "ESPN+"])
        #expect(try #require(fixtureGames.first { $0.id == "9002" }).broadcasts.isEmpty)
        #expect(try #require(fixtureGames.first { $0.id == "9007" }).broadcasts.isEmpty)
    }

    @Test func tennisRangeKeepsCompositeIDsAndDropsRowsWithoutCompetition() throws {
        let games = try ESPNPersonalizedDecoder.decode(loadFixture("personalized-tennis-range"), sport: .tennis)
        #expect(games.map(\.id) == ["7000~7000-a", "7000~7000002", "7000~7000-c"])
        #expect(Set(games.map(\.id)).count == 3)
        #expect(games.allSatisfy { $0.league.id == "tennis/atp" })
        #expect(!games.contains { $0.name.contains("No Competition Id") })
    }

    @Test func ufcRowsMergeToMainEventWithEarliestStart() throws {
        let games = try ESPNPersonalizedDecoder.decode(loadFixture("personalized-mma-card"), sport: .mma)
        let card = try #require(games.first)
        #expect(games.count == 1)
        #expect(card.id == "8000")
        #expect(card.name == "UFC Night: Main Event")
        #expect(card.home.displayName == "Main Blue")
        #expect(card.startDate == ESPNDateParser.parse("2026-11-22T23:00:00Z"))
    }

    @Test func foreignSportEntriesSkipped() throws {
        let games = try soccer()
        #expect(!games.contains { $0.id == "9100" })
        #expect(games.allSatisfy { $0.league.sport == .soccer })
        let hockey = try ESPNPersonalizedDecoder.decode(loadFixture("personalized-soccer-mixed"), sport: .hockey)
        #expect(hockey.map(\.id) == ["9100"])
        #expect(try ESPNPersonalizedDecoder.decode(loadFixture("personalized-soccer-mixed"), sport: .baseball).isEmpty)
    }

    @Test func offseasonEmptyEnvelopeIsValidMissingSportsThrows() throws {
        #expect(try ESPNPersonalizedDecoder.decode(loadFixture("personalized-baseball-offseason"), sport: .baseball).isEmpty)
        #expect(try ESPNPersonalizedDecoder.decode(Data(#"{"sports":[]}"#.utf8), sport: .soccer).isEmpty)
        #expect(throws: ESPNError.badResponse) { try ESPNPersonalizedDecoder.decode(Data("{}".utf8), sport: .soccer) }
        #expect(throws: ESPNError.badResponse) {
            try ESPNPersonalizedDecoder.decode(Data(#"{"sports":null}"#.utf8), sport: .soccer)
        }
        #expect(throws: ESPNError.badResponse) {
            try ESPNPersonalizedDecoder.decode(Data("not json".utf8), sport: .soccer)
        }
    }
}
