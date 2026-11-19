import Foundation
import SpotterModels
import Testing

@testable import ESPNClient

@Suite struct FlexibleStringTests {
    private func decode(_ json: String) throws -> String? {
        try JSONDecoder().decode([FlexibleString].self, from: Data("[\(json)]".utf8))[0].value
    }

    @Test func hugeNumberDoesNotTrap() throws {
        #expect(try decode("1e300") != nil)
        #expect(try decode("-1e300") != nil)
    }

    @Test func fractionalAndIntegralNumbers() throws {
        #expect(try decode("2.5") == "2.5")
        #expect(try decode("42") == "42")
        #expect(try decode("42.0") == "42")
        #expect(try decode(#""abc""#) == "abc")
        #expect(try decode("null") == nil)
    }

    @Test func eventWithHugeIDOrScoreDoesNotCrashDecoder() throws {
        let json = """
        {"sports":[{"slug":"basketball","leagues":[{"slug":"nba","name":"NBA","abbreviation":"NBA","events":[
        {"id":1e300,"date":"2026-11-18T00:00:00Z","name":"n","status":"pre","competitors":[
          {"id":"1","homeAway":"away","name":"A","score":1e300},{"id":"2","homeAway":"home","name":"B","score":2.5}]},
        {"id":"ok","date":"2026-11-18T00:00:00Z","name":"n","status":"pre","competitors":[
          {"id":"1","homeAway":"away","name":"A"},{"id":"2","homeAway":"home","name":"B"}]}]}]}]}
        """
        let games = try ESPNHeaderDecoder.decode(Data(json.utf8))
        #expect(games.contains { $0.id == "ok" })
    }
}

@Suite struct ESPNDateParserTests {
    @Test func acceptsAllDocumentedVariants() {
        let expected = Date(timeIntervalSince1970: 1_794_963_600)  // 2026-11-18T01:00:00Z
        #expect(ESPNDateParser.parse("2026-11-18T01:00Z") == expected)
        #expect(ESPNDateParser.parse("2026-11-18T01:00:00Z") == expected)
        #expect(ESPNDateParser.parse("2026-11-18T01:00:00.500Z") == expected.addingTimeInterval(0.5))
        #expect(ESPNDateParser.parse("garbage") == nil)
        #expect(ESPNDateParser.parse(nil) == nil)
    }
}
