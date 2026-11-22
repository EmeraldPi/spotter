import Foundation
import SpotterModels
import Testing

@testable import ESPNClient

@Suite(.timeLimit(.minutes(1))) struct ESPNRetryTests {
    typealias Step = ScriptedScheduleLoader.Step

    var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        return calendar
    }

    /// 2026-11-17 12:00 New York.
    let now = Date(timeIntervalSince1970: 1_794_934_800)
    let nba = LeagueQuery(sport: .basketball, leagueSlug: "nba")
    let nfl = LeagueQuery(sport: .football, leagueSlug: "nfl")
    let tennis = LeagueQuery(sport: .tennis, leagueSlug: nil, dates: .perDay)

    private func client(_ loader: ScriptedScheduleLoader, _ clock: ScheduleTestClock) -> ESPNScheduleClient {
        ESPNScheduleClient(loader: loader, sleep: { try await clock.sleep($0) })
    }

    private func fetch(
        _ queries: [LeagueQuery], loader: ScriptedScheduleLoader, clock: ScheduleTestClock
    ) async -> ScheduleFetchResult {
        await client(loader, clock).fetch(queries, now: now, calendar: calendar)
    }

    // MARK: Retryable HTTP

    @Test func http502Then200Recovers() async throws {
        let loader = ScriptedScheduleLoader([("league=nba", [.ok(Data(), status: 502), .ok(try loadFixture("header-nba"))])])
        let clock = ScheduleTestClock(autoAdvance: true)
        let result = await fetch([nba], loader: loader, clock: clock)
        #expect(await loader.totalAttempts == 2)
        #expect(await clock.sleeps == [.seconds(2)])
        #expect(result.failedQueries.isEmpty)
        #expect(!result.games.isEmpty)
    }

    @Test func http502TwiceStaysFailed() async {
        let loader = ScriptedScheduleLoader([("league=nba", [.ok(Data(), status: 502)])])
        let clock = ScheduleTestClock(autoAdvance: true)
        let result = await fetch([nba], loader: loader, clock: clock)
        #expect(await loader.totalAttempts == 2)
        #expect(await clock.sleeps == [.seconds(2)])
        #expect(result.games.isEmpty)
        #expect(result.failedQueries == [nba])
    }

    @Test(arguments: [500, 503, 504, 599])
    func retryableStatusesRecover(status: Int) async throws {
        let loader = ScriptedScheduleLoader([("league=nba", [.ok(Data(), status: status), .ok(try loadFixture("header-nba"))])])
        let clock = ScheduleTestClock(autoAdvance: true)
        let result = await fetch([nba], loader: loader, clock: clock)
        #expect(await loader.totalAttempts == 2)
        #expect(await clock.sleeps == [.seconds(2)])
        #expect(result.failedQueries.isEmpty)
        #expect(!result.games.isEmpty)
    }

    @Test(arguments: [500, 503, 504, 599])
    func retryableStatusesStopAfterTwoAttempts(status: Int) async {
        let loader = ScriptedScheduleLoader([("league=nba", [.ok(Data(), status: status)])])
        let clock = ScheduleTestClock(autoAdvance: true)
        let result = await fetch([nba], loader: loader, clock: clock)
        #expect(await loader.totalAttempts == 2)
        #expect(await clock.sleeps.count == 1)
        #expect(result.failedQueries == [nba])
    }

    // MARK: Never retried

    @Test(arguments: [300, 301, 400, 401, 403, 404, 429, 499, 600])
    func nonRetryableStatusesNeverRetry(status: Int) async throws {
        let headers = status == 429 ? ["Retry-After": "1"] : [:]
        let loader = ScriptedScheduleLoader([
            ("league=nba", [.ok(Data(), status: status, headers: headers), .ok(try loadFixture("header-nba"))])
        ])
        let clock = ScheduleTestClock(autoAdvance: true)
        let result = await fetch([nba], loader: loader, clock: clock)
        #expect(await loader.totalAttempts == 1)
        #expect(await clock.sleeps.isEmpty)
        #expect(result.failedQueries == [nba])
    }

    @Test func http404And429NeverRetry() async throws {
        for status in [404, 429, 401, 403] {
            let headers = status == 429 ? ["Retry-After": "2"] : [:]
            let loader = ScriptedScheduleLoader([("league=nba", [.ok(Data(), status: status, headers: headers)])])
            let clock = ScheduleTestClock(autoAdvance: true)
            let result = await fetch([nba], loader: loader, clock: clock)
            #expect(await loader.totalAttempts == 1, "status \(status)")
            #expect(await clock.sleeps.isEmpty, "status \(status)")
            #expect(result.failedQueries == [nba])
        }
    }

    @Test func malformed200NeverRetries() async throws {
        let loader = ScriptedScheduleLoader([
            ("league=nba", [.ok(Data(#"{"oops":"#.utf8)), .ok(try loadFixture("header-nba"))])
        ])
        let clock = ScheduleTestClock(autoAdvance: true)
        let result = await fetch([nba], loader: loader, clock: clock)
        #expect(await loader.totalAttempts == 1)
        #expect(await clock.sleeps.isEmpty)
        #expect(result.games.isEmpty)
        #expect(result.failedQueries == [nba])
    }

    // MARK: Timeouts and transport errors

    @Test(arguments: [
        URLError(.timedOut) as any Error,
        NSError(domain: NSURLErrorDomain, code: NSURLErrorTimedOut) as any Error,
    ])
    func timeoutThen200Recovers(error: any Error) async throws {
        let loader = ScriptedScheduleLoader([("league=nba", [.fail(error), .ok(try loadFixture("header-nba"))])])
        let clock = ScheduleTestClock(autoAdvance: true)
        let result = await fetch([nba], loader: loader, clock: clock)
        #expect(await loader.totalAttempts == 2)
        #expect(await clock.sleeps == [.seconds(2)])
        #expect(result.failedQueries.isEmpty)
        #expect(!result.games.isEmpty)
    }

    @Test func timeoutTwiceStaysFailed() async {
        let loader = ScriptedScheduleLoader([("league=nba", [.fail(URLError(.timedOut))])])
        let clock = ScheduleTestClock(autoAdvance: true)
        let result = await fetch([nba], loader: loader, clock: clock)
        #expect(await loader.totalAttempts == 2)
        #expect(await clock.sleeps == [.seconds(2)])
        #expect(result.failedQueries == [nba])
    }

    @Test(arguments: [
        URLError(.notConnectedToInternet), URLError(.networkConnectionLost), URLError(.cannotFindHost),
        URLError(.dnsLookupFailed), URLError(.secureConnectionFailed), URLError(.serverCertificateUntrusted),
        URLError(.cannotConnectToHost),
    ])
    func offlineAndTLSNeverRetry(error: URLError) async throws {
        let loader = ScriptedScheduleLoader([("league=nba", [.fail(error), .ok(try loadFixture("header-nba"))])])
        let clock = ScheduleTestClock(autoAdvance: true)
        let result = await fetch([nba], loader: loader, clock: clock)
        #expect(await loader.totalAttempts == 1)
        #expect(await clock.sleeps.isEmpty)
        #expect(result.failedQueries == [nba])
    }

    @Test(arguments: [
        CancellationError() as any Error,
        URLError(.cancelled) as any Error,
        NSError(domain: NSURLErrorDomain, code: NSURLErrorCancelled) as any Error,
    ])
    func cancellationIsNotTimeout(error: any Error) async throws {
        let loader = ScriptedScheduleLoader([("league=nba", [.fail(error), .ok(try loadFixture("header-nba"))])])
        let clock = ScheduleTestClock(autoAdvance: true)
        let result = await fetch([nba], loader: loader, clock: clock)
        #expect(await loader.totalAttempts == 1)
        #expect(await clock.sleeps.isEmpty)
        #expect(result.failedQueries == [nba])
    }

    // MARK: Cancellation

    @Test func cancelDuringRetryDelayDoesNotRequestAgain() async throws {
        let loader = ScriptedScheduleLoader([("league=nba", [.ok(Data(), status: 502), .ok(try loadFixture("header-nba"))])])
        let clock = ScheduleTestClock()
        let client = client(loader, clock)
        let (queries, now, calendar) = ([nba], now, calendar)
        let task = Task { await client.fetch(queries, now: now, calendar: calendar) }
        await clock.waitForPendingSleeps(1)
        #expect(await loader.totalAttempts == 1)
        task.cancel()
        await clock.advance(by: .seconds(2))
        let result = await task.value
        #expect(await loader.totalAttempts == 1)
        #expect(await clock.pendingSleepCount == 0)
        #expect(result.games.isEmpty)
        #expect(result.failedQueries == [nba])
    }

    @Test func preCancelledWorkMakesNoRequests() async throws {
        let loader = ScriptedScheduleLoader([("league=nba", [.ok(try loadFixture("header-nba"))])])
        let clock = ScheduleTestClock(autoAdvance: true)
        let client = client(loader, clock)
        let (queries, now, calendar) = ([nba], now, calendar)
        let result = await Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return await client.fetch(queries, now: now, calendar: calendar)
        }.value
        #expect(await loader.totalAttempts == 0)
        #expect(await clock.sleeps.isEmpty)
        #expect(result.games.isEmpty)
    }

    // MARK: Scope / fan-out

    @Test func perDayFailureDoesNotRepeatHealthySibling() async throws {
        let loader = ScriptedScheduleLoader([
            ("dates=20261117", [.ok(Data(), status: 502)]),
            ("dates=20261118", [.ok(try loadFixture("header-nba"))]),
        ])
        let clock = ScheduleTestClock(autoAdvance: true)
        let result = await fetch([tennis], loader: loader, clock: clock)
        #expect(await loader.attempts(matching: "dates=20261117") == 2)
        #expect(await loader.attempts(matching: "dates=20261118") == 1)
        #expect(await clock.sleeps == [.seconds(2)])
        #expect(result.failedQueries == [tennis])
        #expect(!result.games.isEmpty)
    }

    @Test func healthyQueriesFinishWhileAnotherWaitsToRetry() async throws {
        let loader = ScriptedScheduleLoader([
            ("league=nba", [.ok(try loadFixture("header-nba"))]),
            ("league=nfl", [.ok(Data(), status: 503), .ok(try loadFixture("header-nba"))]),
        ])
        let clock = ScheduleTestClock()
        let client = client(loader, clock)
        let (queries, now, calendar) = ([nba, nfl], now, calendar)
        let task = Task { await client.fetch(queries, now: now, calendar: calendar) }
        await clock.waitForPendingSleeps(1)
        #expect(await loader.attempts(matching: "league=nba") == 1)
        #expect(await loader.attempts(matching: "league=nfl") == 1)
        await clock.advance(by: .seconds(2))
        let result = await task.value
        #expect(await loader.attempts(matching: "league=nba") == 1)
        #expect(await loader.attempts(matching: "league=nfl") == 2)
        #expect(result.failedQueries.isEmpty)
        #expect(!result.games.isEmpty)
    }

    @Test func thirteenFailingURLsUseAtMostTwentySixAttempts() async {
        let loader = ScriptedScheduleLoader([("espn.com", [.ok(Data(), status: 502)])])
        let clock = ScheduleTestClock(autoAdvance: true)
        let queries = LeagueCatalog.defaultQueries
        let result = await fetch(queries, loader: loader, clock: clock)
        let requests = await loader.requests
        let perURL = Dictionary(grouping: requests, by: { $0.url! }).mapValues(\.count)
        #expect(result.failedQueries.count == 11)
        #expect(result.failedQueries == queries)
        // 13 primary URLs (26 attempts) plus the five personalized fallback URLs (10 attempts), one per failed discovery.
        #expect(requests.count == 26 + 10)
        #expect(perURL.count == 13 + 5)
        #expect(perURL.values.allSatisfy { $0 == 2 })
        #expect(await clock.sleeps.count == 13 + 5)
        #expect(await clock.sleeps.allSatisfy { $0 == .seconds(2) })
    }

    @Test func everyAttemptKeepsFifteenSecondTimeout() async throws {
        let loader = ScriptedScheduleLoader([("league=nba", [.ok(Data(), status: 502), .ok(try loadFixture("header-nba"))])])
        let clock = ScheduleTestClock(autoAdvance: true)
        _ = await fetch([nba], loader: loader, clock: clock)
        let requests = await loader.requests
        #expect(requests.count == 2)
        #expect(requests.allSatisfy { $0.timeoutInterval == 15 })
    }
}
