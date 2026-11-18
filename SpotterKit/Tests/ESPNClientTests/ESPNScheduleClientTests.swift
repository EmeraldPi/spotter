import Foundation
import SpotterModels
import Testing

@testable import ESPNClient

@Suite struct ESPNScheduleClientTests {
    var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        return calendar
    }

    let nba = LeagueQuery(sport: .basketball, leagueSlug: "nba")
    let nfl = LeagueQuery(sport: .football, leagueSlug: "nfl")

    @Test func partialFailureKeepsOtherLeagues() async throws {
        let loader = StubLoader([
            ("league=nba", .ok(try loadFixture("header-nba"), status: 200)),
            ("league=nfl", .ok(Data(), status: 400)),
        ])
        let result = await ESPNScheduleClient(loader: loader).fetch([nba, nfl], now: Date(), calendar: calendar)
        #expect(!result.games.isEmpty)
        #expect(result.failedQueries == [nfl])
        #expect(!result.isCompleteFailure)
    }

    @Test func allFailIsCompleteFailure() async {
        let loader = StubLoader([("espn.com", .failure)])
        let result = await ESPNScheduleClient(loader: loader).fetch([nba, nfl], now: Date(), calendar: calendar)
        #expect(result.games.isEmpty)
        #expect(result.failedQueries == [nba, nfl])
        #expect(result.isCompleteFailure)
    }

    @Test func deduplicatesAcrossQueries() async throws {
        let data = try loadFixture("header-soccer-discovery")
        let loader = StubLoader([("sport=soccer", .ok(data, status: 200))])
        let discovery = LeagueQuery(sport: .soccer, leagueSlug: nil)
        let single = LeagueQuery(sport: .soccer, leagueSlug: "eng.1")
        let both = await ESPNScheduleClient(loader: loader).fetch([discovery, single], now: Date(), calendar: calendar)
        let only = await ESPNScheduleClient(loader: loader).fetch([discovery], now: Date(), calendar: calendar)
        #expect(!both.games.isEmpty)
        #expect(both.games.count == only.games.count)
        #expect(Set(both.games.map(\.id)).count == both.games.count)
        #expect(both.games.map(\.startDate) == both.games.map(\.startDate).sorted())
    }
}
