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

    /// Fixture whose first game's name is replaced with `tag`; returns (data, game id, original name).
    private func variant(_ tag: String, original: String) throws -> Data {
        let text = String(decoding: try loadFixture("header-nba"), as: UTF8.self)
        return Data(text.replacingOccurrences(of: original, with: tag).utf8)
    }

    private func firstGame() throws -> Game {
        try #require(try ESPNHeaderDecoder.decode(loadFixture("header-nba")).first)
    }

    @Test func earlierQueryWinsOverLaterQuery() async throws {
        let first = try firstGame()
        let loader = StubLoader([
            ("dates=20261116-20261119", .ok(try variant("VERSION-RANGE", original: first.name), status: 200)),
            ("dates=20261117", .ok(try variant("VERSION-TODAY", original: first.name), status: 200)),
            ("dates=20261118", .ok(try variant("VERSION-TOMORROW", original: first.name), status: 200)),
        ])
        let range = LeagueQuery(sport: .basketball, leagueSlug: "nba")
        let perDay = LeagueQuery(sport: .basketball, leagueSlug: "nba", dates: .perDay)
        let now = Date(timeIntervalSince1970: 1_794_934_800)  // 2026-11-17 12:00 New York
        let result = await ESPNScheduleClient(loader: loader).fetch([range, perDay], now: now, calendar: calendar)
        #expect(await loader.requested.count == 3)
        #expect(result.games.filter { $0.id == first.id }.count == 1)
        #expect(result.games.first { $0.id == first.id }?.name == "VERSION-RANGE")
    }

    @Test func perDayTodayWinsOverTomorrow() async throws {
        let first = try firstGame()
        let loader = StubLoader([
            ("dates=20261117", .ok(try variant("VERSION-TODAY", original: first.name), status: 200)),
            ("dates=20261118", .ok(try variant("VERSION-TOMORROW", original: first.name), status: 200)),
        ])
        let perDay = LeagueQuery(sport: .basketball, leagueSlug: "nba", dates: .perDay)
        let now = Date(timeIntervalSince1970: 1_794_934_800)
        for _ in 0..<20 {
            let result = await ESPNScheduleClient(loader: loader).fetch([perDay], now: now, calendar: calendar)
            #expect(result.games.first { $0.id == first.id }?.name == "VERSION-TODAY")
        }
        #expect(await loader.requested.count == 40)
    }
}
