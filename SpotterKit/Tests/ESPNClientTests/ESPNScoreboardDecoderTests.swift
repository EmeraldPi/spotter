import Foundation
import SpotterModels
import Testing

@testable import ESPNClient

@Suite struct ESPNScoreboardDecoderTests {
    @Test func scoreboardDecodesCFB() throws {
        let games = try ESPNScoreboardDecoder.decode(loadFixture("scoreboard-cfb"), sport: .football)
        #expect(!games.isEmpty)
        #expect(games.allSatisfy { $0.league.id == "football/college-football" })
        let withNational = try #require(games.first { !$0.nationalBroadcasts.isEmpty })
        #expect(withNational.nationalBroadcasts.allSatisfy { !$0.shortName.isEmpty })
        for game in games {
            #expect(!game.home.abbreviation.isEmpty)
            #expect(game.home.logoURL != nil)
            #expect(game.away.logoURL != nil)
            #expect(game.home.isHome && !game.away.isHome)
        }
    }

    @Test func fallsBackToCompetitionBroadcasts() throws {
        let json = """
        {"leagues":[{"slug":"college-football","name":"NCAA","abbreviation":"NCAAF"}],
         "events":[{"id":"1","date":"2026-11-21T17:00Z","name":"A at B","shortName":"A @ B",
          "competitions":[{"competitors":[
            {"id":"1","homeAway":"away","team":{"id":"1","abbreviation":"A","displayName":"A Team","name":"A"}},
            {"id":"2","homeAway":"home","team":{"id":"2","abbreviation":"B","displayName":"B Team","name":"B"}}],
           "status":{"type":{"state":"pre","shortDetail":"s","detail":"d"}},
           "broadcasts":[{"market":"national","names":["ABC","ESPN2"]}]}]}]}
        """
        let games = try ESPNScoreboardDecoder.decode(Data(json.utf8), sport: .football)
        let game = try #require(games.first)
        #expect(game.broadcasts.map { $0.shortName } == ["ABC", "ESPN2"])
        #expect(game.broadcasts.allSatisfy { $0.isNational })
    }

    @Test func errorBodyThrowsBadResponse() {
        let body = Data(#"{"code":400,"message":"x"}"#.utf8)
        #expect(throws: ESPNError.badResponse) { try ESPNScoreboardDecoder.decode(body, sport: .football) }
    }
}
