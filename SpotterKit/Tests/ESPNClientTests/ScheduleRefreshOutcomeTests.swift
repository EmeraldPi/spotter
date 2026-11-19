import Foundation
import SpotterModels
import Testing

@testable import ESPNClient

@Suite struct ScheduleRefreshOutcomeTests {
    private static let nba = League(id: "basketball/nba", sport: .basketball, slug: "nba", name: "NBA", abbreviation: "NBA")
    private static let epl = League(id: "soccer/eng.1", sport: .soccer, slug: "eng.1", name: "EPL", abbreviation: "EPL")
    private static let now = Date(timeIntervalSince1970: 1_800_000_000)

    private static func game(_ id: String, _ league: League, start: TimeInterval) -> Game {
        func competitor(_ n: String, home: Bool) -> Competitor {
            Competitor(
                key: TeamKey(leagueID: "x", teamID: n), displayName: n, shortName: n, abbreviation: n,
                location: nil, colorHex: nil, alternateColorHex: nil, logoURL: nil, logoDarkURL: nil, score: nil,
                isHome: home)
        }
        return Game(
            id: id, league: league, startDate: Date(timeIntervalSince1970: start), name: id, shortName: id,
            status: GameStatus(state: .scheduled, shortDetail: "", detail: ""),
            away: competitor("a", home: false), home: competitor("h", home: true), broadcasts: [])
    }

    private let cached = [ScheduleRefreshOutcomeTests.game("old", ScheduleRefreshOutcomeTests.nba, start: 1)]
    private let q = LeagueQuery(sport: .basketball, leagueSlug: "nba")

    @Test func completeFailureKeepsCacheWithRelativeMessage() {
        let fetched = Self.now.addingTimeInterval(-7200)
        let result = ScheduleFetchResult(games: [], failedQueries: [q], attemptedQueryCount: 1)
        let outcome = ScheduleRefreshOutcome.apply(result: result, cached: cached, lastFullFetch: fetched, now: Self.now)
        #expect(outcome.games.map(\.id) == ["old"])
        #expect(outcome.lastFullFetch == fetched)
        let expectedRelative = fetched.formatted(.relative(presentation: .named))
        #expect(outcome.problem == "Couldn't reach ESPN. Showing schedule from \(expectedRelative).")
    }

    @Test func completeFailureWithoutCacheHasShortMessage() {
        let result = ScheduleFetchResult(games: [], failedQueries: [q], attemptedQueryCount: 1)
        let outcome = ScheduleRefreshOutcome.apply(result: result, cached: [], lastFullFetch: nil, now: Self.now)
        #expect(outcome.games.isEmpty)
        #expect(outcome.lastFullFetch == nil)
        #expect(outcome.problem == "Couldn't reach ESPN.")
    }

    @Test func partialFailureMergesAndReports() {
        let fresh = [Self.game("e1", Self.epl, start: 2)]
        let result = ScheduleFetchResult(games: fresh, failedQueries: [q], attemptedQueryCount: 2)
        let outcome = ScheduleRefreshOutcome.apply(result: result, cached: cached, lastFullFetch: nil, now: Self.now)
        #expect(outcome.games.map(\.id) == ["old", "e1"])
        #expect(outcome.lastFullFetch == Self.now)
        #expect(outcome.problem == "Some leagues couldn't load.")
    }

    @Test func successReplacesGamesAndClearsProblem() {
        let fresh = [Self.game("new", Self.nba, start: 3)]
        let result = ScheduleFetchResult(games: fresh, failedQueries: [], attemptedQueryCount: 1)
        let outcome = ScheduleRefreshOutcome.apply(result: result, cached: cached, lastFullFetch: nil, now: Self.now)
        #expect(outcome.games.map(\.id) == ["new"])
        #expect(outcome.lastFullFetch == Self.now)
        #expect(outcome.problem == nil)
    }
}
