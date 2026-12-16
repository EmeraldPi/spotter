import Foundation
import SpotterModels
import Testing

@testable import ESPNClient

/// Live Score Freshness #03 package seams for the synthetic baseline spec (see
/// `Fixtures/baseline-live.json` / `baseline-final.json`): decode, one targeted client fetch,
/// and the merge outcomes the hosted store baseline builds on. Synthetic reconstruction of
/// Bradford–Manchester City `401932185` (39′, 0–2 cached; FT 0–5 targeted) plus a second game
/// in the same competition/date — not a recorded phone response.
@Suite struct ScheduleBaselineTests {
    private static let bradfordID = "401932185"
    private static let secondID = "401932186"
    private static let now = Date(timeIntervalSince1970: 1_766_000_000)

    private func liveGames() throws -> [Game] {
        try ESPNHeaderDecoder.decode(loadFixture("baseline-live"))
    }

    private func finalGames() throws -> [Game] {
        try ESPNHeaderDecoder.decode(loadFixture("baseline-final"))
    }

    @Test func baselineLiveFixtureDecodesTwoGamesInOneCompetition() throws {
        let games = try liveGames()
        #expect(games.map(\.id) == [Self.bradfordID, Self.secondID])
        let bradford = try #require(games.first { $0.id == Self.bradfordID })
        #expect(bradford.league.id == "soccer/eng.1")
        #expect(bradford.league.slug == "eng.1")
        #expect(bradford.status.state == .live)
        #expect(bradford.status.shortDetail == "39'")
        #expect(bradford.home.displayName == "Bradford" && bradford.home.score == "0")
        #expect(bradford.away.displayName == "Manchester City" && bradford.away.score == "2")
        #expect(games.first { $0.id == Self.secondID }?.startDate == bradford.startDate)
    }

    @Test func targetedClientFetchUsesOneLeagueURLAndDecodesFinal() async throws {
        let data = try loadFixture("baseline-final")
        let loader = ScriptedScheduleLoader([("league=eng.1", [.ok(data)])])
        let client = ESPNScheduleClient(loader: loader, sleep: { _ in })
        let league = League(id: "soccer/eng.1", sport: .soccer, slug: "eng.1", name: "Premier League", abbreviation: "EPL")
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let result = await client.fetch([LeagueCatalog.pollQuery(for: league)], now: Self.now, calendar: calendar)
        #expect(result.games.map(\.id) == [Self.bradfordID, Self.secondID])
        #expect(result.games.first { $0.id == Self.bradfordID }?.status.state == .final)
        #expect(result.games.first { $0.id == Self.bradfordID }?.away.score == "5")
        #expect(result.failedQueries.isEmpty)
        #expect(result.report?.kind == .full)
        #expect(await loader.totalAttempts == 1)
        #expect(await loader.attempts(matching: "league=eng.1") == 1)
        #expect(data.count > 0)  // Decoded-byte baseline for this payload is the fixture body itself.
    }

    @Test func pollMergeAppliesFinalAndClockOnlySecondGame() throws {
        let merged = ScheduleMerge.mergingPoll(cached: try liveGames(), polled: try finalGames())
        let bradford = merged.first { $0.id == Self.bradfordID }
        #expect(bradford?.status.state == .final)
        #expect(bradford?.home.score == "0" && bradford?.away.score == "5")
        let second = merged.first { $0.id == Self.secondID }
        #expect(second?.status.state == .live && second?.status.shortDetail == "40'")
        #expect(second?.home.score == second?.away.score)
    }

    @Test func pollMergeProtectsFinalFromStaleLiveCopy() throws {
        let merged = ScheduleMerge.mergingPoll(cached: try finalGames(), polled: try liveGames())
        #expect(merged.first { $0.id == Self.bradfordID }?.status.state == .final)
        #expect(merged.first { $0.id == Self.bradfordID }?.away.score == "5")
    }

    /// Baseline deviation D2 at the merge seam: full-result merging has no final protection,
    /// so a stale live copy currently replaces a fresher final. The expectation is the desired
    /// behavior (final retained), recorded as a known issue — not a pin of the buggy outcome.
    /// (Full-omission drop behavior, D3, is probed at the hosted store seam instead: pure
    /// merge has no coverage context, so it does not belong as a passing pin here.)
    @Test func fullMergeShouldRetainFinalOverStaleLiveCopy() throws {
        let result = ScheduleFetchResult(games: try liveGames(), failedQueries: [], attemptedQueryCount: 1)
        let merged = ScheduleMerge.mergingPartialResult(cached: try finalGames(), result: result)
        withKnownIssue("D2: mergingPartialResult lets a stale live copy replace a fresher final") {
            #expect(merged.first { $0.id == Self.bradfordID }?.status.state == .final)
            #expect(merged.first { $0.id == Self.bradfordID }?.away.score == "5")
        }
    }
}
