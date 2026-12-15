import Foundation
import SpotterModels
import Testing

@testable import ESPNClient

@Suite(.timeLimit(.minutes(1))) struct DiscoveryFallbackTests {
    typealias Step = ScriptedScheduleLoader.Step

    var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        return calendar
    }

    /// 2026-11-17 12:00 New York (range 20261116-20261119, days 20261117 / 20261118).
    let now = Date(timeIntervalSince1970: 1_794_934_800)
    let soccer = LeagueQuery(sport: .soccer, leagueSlug: nil)
    let baseball = LeagueQuery(sport: .baseball, leagueSlug: nil)

    static let personalizedSoccer = "personalized/v2/scoreboard/header?sport=soccer"
    static let headerSoccer = "apis/v2/scoreboard/header?sport=soccer"

    private func fetch(
        _ queries: [LeagueQuery] = LeagueCatalog.defaultQueries, loader: ScriptedScheduleLoader,
        clock: ScheduleTestClock = ScheduleTestClock(autoAdvance: true),
        onResult: @escaping @Sendable (LeagueQuery, [Game]) async -> Void = { _, _ in }
    ) async -> ScheduleFetchResult {
        let client = ESPNScheduleClient(
            loader: loader, sleep: { try await clock.sleep($0) }, timestamp: { Date(timeIntervalSince1970: 0) },
            elapsed: { await clock.now })
        return await client.fetch(queries, now: now, calendar: calendar, onQueryResult: onResult)
    }

    /// Healthy answers for every catalog URL, optionally preceded by overrides.
    private func rules(_ overrides: [(String, [Step])] = []) throws -> [(String, [Step])] {
        overrides + [
            ("apis/site/v2", [.ok(try loadFixture("scoreboard-cfb"))]),
            ("espn.com", [.ok(try loadFixture("header-nba"))]),
        ]
    }

    private func personalizedRequests(_ loader: ScriptedScheduleLoader) async -> [String] {
        await loader.requests.compactMap(\.url?.absoluteString).filter { $0.contains("personalized") }
    }

    private func allFiveFailRules() throws -> [(String, [Step])] {
        try rules([
            ("personalized/v2/scoreboard/header?sport=soccer", [.ok(try loadFixture("personalized-soccer-mixed"))]),
            ("personalized/v2/scoreboard/header?sport=hockey", [.ok(try loadFixture("personalized-soccer-mixed"))]),
            ("personalized/v2/scoreboard/header?sport=baseball", [.ok(try loadFixture("personalized-baseball-offseason"))]),
            ("personalized/v2/scoreboard/header?sport=mma", [.ok(try loadFixture("personalized-mma-card"))]),
            ("personalized/v2/scoreboard/header?sport=tennis", [.ok(try loadFixture("personalized-tennis-range"))]),
            ("header?sport=soccer", [.ok(Data(), status: 502)]),
            ("header?sport=hockey", [.ok(Data(), status: 502)]),
            ("header?sport=baseball", [.ok(Data(), status: 502)]),
            ("header?sport=mma", [.ok(Data(), status: 502)]),
            ("header?sport=tennis", [.ok(Data(), status: 502)]),
        ])
    }

    // MARK: One request per failed discovery

    @Test func oneRequestPerFailedDiscovery() async throws {
        let loader = ScriptedScheduleLoader(
            try rules([
                (Self.personalizedSoccer, [.ok(try loadFixture("personalized-soccer-mixed"))]),
                (Self.headerSoccer, [.ok(Data(), status: 502)]),
            ]))
        let result = await fetch(loader: loader)
        #expect(await loader.attempts(matching: Self.headerSoccer) == 2)
        let requests = await personalizedRequests(loader)
        #expect(
            requests == [
                "https://site.api.espn.com/apis/personalized/v2/scoreboard/header?sport=soccer&dates=20261116-20261119&limit=500"
            ])
        let expected = try ESPNPersonalizedDecoder.decode(try loadFixture("personalized-soccer-mixed"), sport: .soccer)
        #expect(!expected.isEmpty)
        let ids = Set(result.games.map(\.id))
        #expect(Set(expected.map(\.id)).isSubset(of: ids))
        #expect(result.failedQueries == [soccer])
    }

    @Test func allFiveDiscoveriesFailGiveFiveFallbacks() async throws {
        let loader = ScriptedScheduleLoader(try allFiveFailRules())
        let result = await fetch(loader: loader)
        let requests = await personalizedRequests(loader)
        #expect(requests.count == 5)
        #expect(
            Set(requests.compactMap { $0.split(separator: "?").last?.split(separator: "&").first.map(String.init) })
                == ["sport=soccer", "sport=hockey", "sport=baseball", "sport=mma", "sport=tennis"])
        #expect(requests.allSatisfy { $0.hasSuffix("dates=20261116-20261119&limit=500") })
        let report = try #require(result.report)
        #expect(report.queries.count == 11 + 5)
        let fallbacks = report.queries.suffix(5).map(\.query)
        #expect(fallbacks.map(\.sport) == [.soccer, .hockey, .baseball, .mma, .tennis])
        #expect(fallbacks.allSatisfy { $0.endpoint == .personalized && $0.leagueSlug == nil && $0.dates == .range })
        // Explicit-league queries are untouched, still in catalog order.
        #expect(report.queries.prefix(11).map(\.query) == LeagueCatalog.defaultQueries)
        #expect(report.queries.prefix(11).filter { $0.outcome != .ok }.count == 5)
    }

    @Test func tennisPartialFailureGivesOneRangeRequest() async throws {
        let result = try await runTennisPartial()
        #expect(result.requests.count == 1)
        #expect(result.requests[0].contains("sport=tennis&dates=20261116-20261119&limit=500"))
        #expect(result.games.contains { $0.id == "7000~7000002" })
    }

    @Test func primaryWinsOverlappingID() async throws {
        let result = try await runTennisPartial()
        let overlap = try #require(result.games.first { $0.id == "7000~7000-a" })
        #expect(overlap.name == "PRIMARY WINS")
        #expect(result.games.filter { $0.id == "7000~7000-a" }.count == 1)
    }

    private static let primaryTennisDay = """
        {"sports":[{"slug":"tennis","leagues":[{"slug":"atp","name":"ATP","abbreviation":"ATP","events":[
        {"id":"7000","competitionId":"7000-a","date":"2026-11-17T15:00:00Z","name":"PRIMARY WINS","status":"pre",
         "fullStatus":{"type":{"state":"pre","shortDetail":"x","detail":"x"}},
         "competitors":[{"id":"1","homeAway":"home","displayName":"A One","abbreviation":"AON"},
                        {"id":"2","homeAway":"away","displayName":"B Two","abbreviation":"BTW"}]}]}]}]}
        """

    private func runTennisPartial() async throws -> (games: [Game], requests: [String]) {
        let loader = ScriptedScheduleLoader(
            try rules([
                ("personalized/v2/scoreboard/header?sport=tennis", [.ok(try loadFixture("personalized-tennis-range"))]),
                ("header?sport=tennis&dates=20261118", [.ok(Data(), status: 502)]),
                ("header?sport=tennis&dates=20261117", [.ok(Data(Self.primaryTennisDay.utf8))]),
            ]))
        let result = await fetch(loader: loader) { query, games in
            if query.endpoint == .personalized {
                #expect(!games.contains { $0.id == "7000~7000-a" })
                #expect(games.contains { $0.id == "7000~7000002" })
            }
        }
        return (result.games, await personalizedRequests(loader))
    }

    @Test func header429AndDecodeStillFallBack() async throws {
        let failures: [Step] = [.ok(Data(), status: 429), .ok(Data("{}".utf8))]
        for failure in failures {
            let loader = ScriptedScheduleLoader(
                try rules([
                    (Self.personalizedSoccer, [.ok(try loadFixture("personalized-soccer-mixed"))]),
                    (Self.headerSoccer, [failure]),
                ]))
            let result = await fetch(loader: loader)
            #expect(await loader.attempts(matching: Self.headerSoccer) == 1)
            #expect(await personalizedRequests(loader).count == 1)
            #expect(result.games.contains { $0.id == "9002" })
            #expect(result.failedQueries == [soccer])
        }
    }

    @Test func fallbackFailureNeverRecurses() async throws {
        let cases: [(Step, Int)] = [
            (.ok(Data(), status: 502), 2), (.ok(Data(), status: 429), 1), (.ok(Data("{}".utf8)), 1),
        ]
        for (step, attempts) in cases {
            let loader = ScriptedScheduleLoader(
                try rules([(Self.personalizedSoccer, [step]), (Self.headerSoccer, [.ok(Data(), status: 502)])]))
            let result = await fetch(loader: loader)
            #expect(await loader.attempts(matching: Self.personalizedSoccer) == attempts)
            #expect(await personalizedRequests(loader).count == attempts)
            #expect(result.failedQueries == [soccer])
        }
    }

    @Test func healthyOrExplicitQueriesNeverFallBack() async throws {
        let loader = ScriptedScheduleLoader(
            try rules([("league=nfl", [.ok(Data(), status: 503)]), ("apis/site/v2", [.ok(Data(), status: 500)])]))
        let result = await fetch(loader: loader)
        #expect(await personalizedRequests(loader).isEmpty)
        #expect(result.failedQueries.map(\.leagueSlug).contains("nfl"))
        #expect(result.failedQueries.map(\.leagueSlug).contains("college-football"))
        #expect(result.report?.queries.count == 11)

        let healthy = ScriptedScheduleLoader(try rules())
        _ = await fetch(loader: healthy)
        #expect(await personalizedRequests(healthy).isEmpty)
    }

    @Test func cancelledPrimaryNeverStartsFallback() async throws {
        let loader = ScriptedScheduleLoader(try rules([(Self.headerSoccer, [.ok(Data(), status: 502)])]))
        let clock = ScheduleTestClock()
        let client = ESPNScheduleClient(
            loader: loader, sleep: { try await clock.sleep($0) }, timestamp: { Date(timeIntervalSince1970: 0) },
            elapsed: { await clock.now })
        let calendar = calendar
        let now = now
        let task = Task { await client.fetch(LeagueCatalog.defaultQueries, now: now, calendar: calendar) }
        await clock.waitForPendingSleeps(1)
        task.cancel()
        _ = await task.value
        #expect(await personalizedRequests(loader).isEmpty)
    }

    @Test func attemptBoundIsThirtySix() async throws {
        let loader = ScriptedScheduleLoader([("espn.com", [.ok(Data(), status: 503)])])
        let result = await fetch(loader: loader)
        let total = await loader.totalAttempts
        #expect(total <= 36)
        #expect(total == 26 + 10)
        #expect(await personalizedRequests(loader).count == 10)
        #expect(result.games.isEmpty)
    }

    // MARK: Coverage and accounting

    @Test func fallbackRetainsFailedCoverage() async throws {
        let loader = ScriptedScheduleLoader(
            try rules([
                (Self.personalizedSoccer, [.ok(try loadFixture("personalized-soccer-mixed"))]),
                (Self.headerSoccer, [.ok(Data(), status: 502)]),
            ]))
        let result = await fetch(loader: loader)
        let fresh = try #require(result.games.first { $0.id == "9002" })
        let old = Game(
            id: "9002", league: fresh.league, startDate: fresh.startDate, name: "OLD", shortName: "OLD",
            status: fresh.status, away: fresh.away, home: fresh.home, broadcasts: [])
        let only = Game(
            id: "cached-only", league: fresh.league, startDate: fresh.startDate, name: "KEPT", shortName: "KEPT",
            status: fresh.status, away: fresh.away, home: fresh.home, broadcasts: [])
        let merged = ScheduleMerge.mergingPartialResult(cached: [old, only], result: result)
        #expect(merged.first { $0.id == "9002" }?.name == fresh.name)
        #expect(merged.contains { $0.id == "cached-only" })
        #expect(merged.filter { $0.id == "9002" }.count == 1)
    }

    @Test func soleFailureWithEmptyFallbackIsCompleteFailure() async throws {
        let loader = ScriptedScheduleLoader([
            ("personalized/v2/scoreboard/header?sport=baseball", [.ok(try loadFixture("personalized-baseball-offseason"))]),
            ("header?sport=baseball", [.ok(Data(), status: 502)]),
        ])
        let result = await fetch([baseball], loader: loader)
        #expect(await personalizedRequests(loader).count == 1)
        #expect(result.games.isEmpty)
        #expect(result.failedQueries == [baseball])
        #expect(result.attemptedQueryCount == 1)
        #expect(result.isCompleteFailure)
    }

    @Test func failedQueriesAndAttemptedCountExcludeFallback() async throws {
        let loader = ScriptedScheduleLoader(try allFiveFailRules())
        let result = await fetch(loader: loader)
        #expect(result.attemptedQueryCount == 11)
        #expect(result.failedQueries.count == 5)
        #expect(result.failedQueries.allSatisfy { $0.endpoint == .header })
        #expect(!result.isCompleteFailure)
    }

    @Test func reportListsFallbackAfterPrimary() async throws {
        let loader = ScriptedScheduleLoader(try allFiveFailRules())
        let result = await fetch(loader: loader)
        let report = try #require(result.report)
        #expect(report.queries.count == 11 + 5)
        let rows = Array(report.queries.suffix(5))
        #expect(rows.allSatisfy { $0.query.endpoint == .personalized && $0.requestCount == 1 })
        let expectedSoccer = try ESPNPersonalizedDecoder.decode(
            try loadFixture("personalized-soccer-mixed"), sport: .soccer
        ).count
        #expect(rows[0].gameCount == expectedSoccer)
        #expect(rows[2].gameCount == 0)  // baseball offseason
        #expect(rows.allSatisfy { $0.outcome == .ok })
    }

    @Test func reportDurationSpansBothPhases() async throws {
        let loader = ScriptedScheduleLoader([
            ("personalized", [.ok(Data(), status: 502)]), ("espn.com", [.ok(Data(), status: 502)]),
        ])
        let result = await fetch([soccer], loader: loader)
        let report = try #require(result.report)
        #expect(report.queries.count == 2)
        #expect(report.queries[0].duration == .seconds(2))
        #expect(report.queries[1].duration == .seconds(2))
        #expect(report.duration == .seconds(4))
    }

    @Test func fallbackEventsReachTheSink() async throws {
        actor Collected {
            var finished: [LeagueQuery] = []
            func add(_ event: ScheduleFetchEvent) {
                if case .queryFinished(let diagnostic) = event { finished.append(diagnostic.query) }
            }
        }
        let collected = Collected()
        let loader = ScriptedScheduleLoader(
            try rules([
                (Self.personalizedSoccer, [.ok(try loadFixture("personalized-soccer-mixed"))]),
                (Self.headerSoccer, [.ok(Data(), status: 502)]),
            ]))
        let clock = ScheduleTestClock(autoAdvance: true)
        let client = ESPNScheduleClient(loader: loader, sleep: { try await clock.sleep($0) })
        _ = await client.fetch(
            LeagueCatalog.defaultQueries, now: now, calendar: calendar, onDiagnostic: { await collected.add($0) })
        let finished = await collected.finished
        #expect(finished.count == 12)
        #expect(finished.last?.endpoint == .personalized)
    }
}
