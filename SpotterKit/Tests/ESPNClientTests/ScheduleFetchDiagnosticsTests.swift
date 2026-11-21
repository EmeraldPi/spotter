import Foundation
import SpotterModels
import SpotterNetworking
import Testing

@testable import ESPNClient

/// Adds a fixed monotonic cost to the manual clock for every request (success or failure).
private struct ClockedLoader: HTTPDataLoading {
    let inner: ScriptedScheduleLoader
    let clock: ScheduleTestClock
    let cost: Duration

    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        do {
            let reply = try await inner.data(for: request)
            await clock.advance(by: cost)
            return reply
        } catch {
            await clock.advance(by: cost)
            throw error
        }
    }
    func download(for request: URLRequest) async throws -> (URL, HTTPURLResponse) { throw URLError(.unsupportedURL) }
    func bytes(for request: URLRequest) async throws -> (HTTPByteStream, HTTPURLResponse) {
        throw URLError(.unsupportedURL)
    }
}

private actor EventLog {
    private(set) var events: [ScheduleFetchEvent] = []
    func append(_ event: ScheduleFetchEvent) { events.append(event) }
    func hasQueryFinished(_ query: LeagueQuery) -> Bool {
        events.contains { if case .queryFinished(let d) = $0 { d.query == query } else { false } }
    }
    func hasRetry(_ query: LeagueQuery) -> Bool {
        events.contains { if case .retryScheduled(let q, _, _) = $0 { q == query } else { false } }
    }
}

private actor Flag {
    private(set) var set = false
    func raise() { set = true }
}

@Suite(.timeLimit(.minutes(1))) struct ScheduleFetchDiagnosticsTests {
    typealias Step = ScriptedScheduleLoader.Step

    var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        return calendar
    }

    /// 2026-11-17 12:00 New York.
    let now = Date(timeIntervalSince1970: 1_794_934_800)
    let fixedDate = Date(timeIntervalSince1970: 1_794_940_000)
    let nba = LeagueQuery(sport: .basketball, leagueSlug: "nba")
    let nfl = LeagueQuery(sport: .football, leagueSlug: "nfl")
    let tennis = LeagueQuery(sport: .tennis, leagueSlug: nil, dates: .perDay)

    private func client(_ loader: any HTTPDataLoading, _ clock: ScheduleTestClock) -> ESPNScheduleClient {
        let fixed = fixedDate
        return ESPNScheduleClient(
            loader: loader, sleep: { try await clock.sleep($0) }, timestamp: { fixed }, elapsed: { await clock.now })
    }

    private func fetch(
        _ queries: [LeagueQuery], loader: any HTTPDataLoading, clock: ScheduleTestClock
    ) async -> ScheduleFetchReport? {
        await client(loader, clock).fetch(queries, now: now, calendar: calendar).report
    }

    // MARK: Outcome classification

    @Test func reportClassifiesEveryOutcome() async throws {
        let cases: [(Step, ScheduleDiagnosticOutcome, Int)] = [
            (.ok(try loadFixture("header-nba")), .ok, 1),
            (.ok(Data(), status: 404), .httpStatus(404), 1),
            (.ok(Data(), status: 429), .httpStatus(429), 1),
            (.ok(Data(), status: 503), .httpStatus(503), 2),
            (.fail(URLError(.timedOut)), .timeout, 2),
            (.fail(NSError(domain: NSURLErrorDomain, code: NSURLErrorTimedOut)), .timeout, 2),
            (.ok(Data("{ not json".utf8)), .decode, 1),
            (.fail(URLError(.notConnectedToInternet)), .network, 1),
            (.fail(URLError(.serverCertificateUntrusted)), .network, 1),
            (.fail(NSError(domain: "Other", code: 7)), .network, 1),
            (.fail(URLError(.cancelled)), .cancelled, 1),
        ]
        for (step, outcome, attempts) in cases {
            let loader = ScriptedScheduleLoader([("league=nba", [step])])
            let clock = ScheduleTestClock(autoAdvance: true)
            let report = try #require(await fetch([nba], loader: loader, clock: clock))
            let row = try #require(report.queries.first)
            #expect(report.queries.count == 1)
            #expect(row.outcome == outcome, "\(outcome)")
            #expect(row.attemptsUsed == attempts, "\(outcome)")
            #expect(row.attempts.count == attempts)
            #expect(row.attempts.last?.outcome == outcome)
            #expect(row.requestCount == 1)
            #expect(row.timestamp == fixedDate)
            #expect(report.timestamp == fixedDate)
            #expect(row.attempts.allSatisfy { $0.timestamp == fixedDate && $0.request != nil })
            if outcome == .ok { #expect(row.gameCount > 0 && row.attempts[0].gameCount == row.gameCount) }
            else { #expect(row.gameCount == 0) }
        }
    }

    @Test func manualClockDurationsCoverFifteenTwoFifteen() async throws {
        let loader = ScriptedScheduleLoader([("league=nba", [.fail(URLError(.timedOut))])])
        let clock = ScheduleTestClock(autoAdvance: true)
        let clocked = ClockedLoader(inner: loader, clock: clock, cost: .seconds(15))
        let report = try #require(await fetch([nba], loader: clocked, clock: clock))
        let row = report.queries[0]
        #expect(row.attempts.map(\.duration) == [.seconds(15), .seconds(15)])
        #expect(row.duration == .seconds(32))
        #expect(report.duration == .seconds(32))
        #expect(row.outcome == .timeout)
    }

    @Test func recovered502Then200IsOkWithTwoAttemptRecords() async throws {
        let loader = ScriptedScheduleLoader([("league=nba", [.ok(Data(), status: 502), .ok(try loadFixture("header-nba"))])])
        let clock = ScheduleTestClock(autoAdvance: true)
        let row = try #require(await fetch([nba], loader: loader, clock: clock)).queries[0]
        #expect(row.outcome == .ok)
        #expect(row.attemptsUsed == 2)
        #expect(row.attempts.map(\.outcome) == [.httpStatus(502), .ok])
        #expect(row.attempts.map(\.attempt) == [1, 2])
    }

    // MARK: Per-day histories

    @Test func perDayReportKeepsBothURLHistories() async throws {
        let payload = try loadFixture("header-nba")
        let loader = ScriptedScheduleLoader([
            ("dates=20261117", [.ok(Data(), status: 502), .ok(payload)]),
            ("dates=20261118", [.ok(Data(), status: 404)]),
        ])
        let clock = ScheduleTestClock(autoAdvance: true)
        let report = try #require(await fetch([tennis], loader: loader, clock: clock))
        let row = report.queries[0]
        #expect(row.outcome == .httpStatus(404))
        #expect(row.attemptsUsed == 2)
        #expect(row.requestCount == 2)
        #expect(row.attempts.map { [$0.urlIndex, $0.attempt] } == [[0, 1], [0, 2], [1, 1]])
        #expect(row.attempts.map(\.outcome) == [.httpStatus(502), .ok, .httpStatus(404)])
        let ids = Set(try ESPNHeaderDecoder.decode(payload).map(\.id))
        #expect(row.gameCount == ids.count)
        #expect(row.gameCount > 0)
    }

    @Test func uniqueCountsIgnoreSameGameOnBothDays() async throws {
        let payload = try loadFixture("header-nba")
        let loader = ScriptedScheduleLoader([("sport=tennis", [.ok(payload)])])
        let clock = ScheduleTestClock(autoAdvance: true)
        let row = try #require(await fetch([tennis], loader: loader, clock: clock)).queries[0]
        let ids = Set(try ESPNHeaderDecoder.decode(payload).map(\.id))
        #expect(row.outcome == .ok)
        #expect(row.gameCount == ids.count)
        #expect(row.attempts.map(\.gameCount) == [ids.count, ids.count])
    }

    @Test func firstFailureFollowsURLIndexNotCompletionOrder() async throws {
        // Day 1 fails last (503 → waits for retry), day 2 fails first (404).
        let loader = ScriptedScheduleLoader([
            ("dates=20261117", [.ok(Data(), status: 503)]),
            ("dates=20261118", [.ok(Data(), status: 404)]),
        ])
        let clock = ScheduleTestClock()
        let c = client(loader, clock)
        let task = Task { await c.fetch([tennis], now: now, calendar: calendar).report }
        await clock.waitForPendingSleeps(1)
        while await loader.attempts(matching: "dates=20261118") == 0 { await Task.yield() }
        await clock.advance(by: .seconds(2))
        let row = try #require(await task.value).queries[0]
        #expect(row.outcome == .httpStatus(503))
        #expect(row.attemptsUsed == 2)
    }

    @Test func reportOrderDoesNotFollowCompletionOrder() async throws {
        let loader = ScriptedScheduleLoader([
            ("league=nba", [.ok(Data(), status: 502), .ok(try loadFixture("header-nba"))]),
            ("league=nfl", [.ok(Data(), status: 404)]),
        ])
        let clock = ScheduleTestClock()
        let c = client(loader, clock)
        let task = Task { await c.fetch([nba, nfl], now: now, calendar: calendar).report }
        await clock.waitForPendingSleeps(1)
        while await loader.attempts(matching: "league=nfl") == 0 { await Task.yield() }
        await clock.advance(by: .seconds(2))
        let report = try #require(await task.value)
        #expect(report.queries.map(\.query) == [nba, nfl])
        #expect(report.queries.map(\.outcome) == [.ok, .httpStatus(404)])
    }

    @Test func eventsArriveBeforeWholeFetchCompletes() async throws {
        let loader = ScriptedScheduleLoader([
            ("league=nba", [.ok(Data(), status: 502), .ok(try loadFixture("header-nba"))]),
            ("league=nfl", [.ok(try loadFixture("header-nba"))]),
        ])
        let clock = ScheduleTestClock()
        let log = EventLog()
        let finished = Flag()
        let c = client(loader, clock)
        let task = Task {
            let result = await c.fetch([nba, nfl], now: now, calendar: calendar, onDiagnostic: { await log.append($0) })
            await finished.raise()
            return result
        }
        await clock.waitForPendingSleeps(1)
        while true {
            let nflDone = await log.hasQueryFinished(nfl)
            let nbaRetry = await log.hasRetry(nba)
            if nflDone && nbaRetry { break }
            await Task.yield()
        }
        #expect(await finished.set == false)
        #expect(!(await log.hasQueryFinished(nba)))
        let before = await log.events
        #expect(before.contains {
            if case .attemptFinished(let a) = $0 { a.query == nba && a.outcome == .httpStatus(502) } else { false }
        })
        await clock.advance(by: .seconds(2))
        _ = await task.value
        #expect(await log.hasQueryFinished(nba))
    }

    // MARK: Request labels

    private func label(_ string: String, _ query: LeagueQuery? = nil) -> ScheduleRequestLabel? {
        ScheduleRequestLabel(url: URL(string: string)!, query: query ?? nba)
    }

    @Test func labelsForBuilderURLsAreCanonicalAndDropGroupsAndLimit() throws {
        let queries: [LeagueQuery] = LeagueCatalog.defaultQueries
        for query in queries {
            for url in ScheduleRequestBuilder.urls(for: query, now: now, calendar: calendar) {
                let label = try #require(ScheduleRequestLabel(url: url, query: query))
                #expect(!label.text.contains("limit"))
                #expect(!label.text.contains("groups"))
                #expect(label.text.contains("dates="))
            }
        }
        let url = try #require(ScheduleRequestBuilder.urls(for: nba, now: now, calendar: calendar).first)
        #expect(ScheduleRequestLabel(url: url, query: nba)?.text
            == "site.web.api.espn.com/apis/v2/scoreboard/header?sport=basketball&league=nba&dates=20261116-20261119")
    }

    @Test(arguments: [
        "https://xtream.example.com:8080/live/user/SENTINELPASS/123.ts",
        "https://m3u.example.com/get.php?username=u&password=SENTINELPASS&type=m3u",
        "https://m3u.example.com/playlist.m3u8?token=SENTINELTOKEN",
        "https://user:SENTINELPASS@site.web.api.espn.com/apis/v2/scoreboard/header?sport=basketball&league=nba&dates=20261117",
        "https://user@site.web.api.espn.com/apis/v2/scoreboard/header?sport=basketball&league=nba&dates=20261117",
        "https://site.web.api.espn.com.evil.example/apis/v2/scoreboard/header?sport=basketball&league=nba&dates=20261117",
        "https://xsite.web.api.espn.com/apis/v2/scoreboard/header?sport=basketball&league=nba&dates=20261117",
        "http://site.web.api.espn.com/apis/v2/scoreboard/header?sport=basketball&league=nba&dates=20261117",
        "https://site.web.api.espn.com:8443/apis/v2/scoreboard/header?sport=basketball&league=nba&dates=20261117",
        "https://site.web.api.espn.com/apis/v2/scoreboard/header/SENTINELTOKEN?sport=basketball&league=nba&dates=20261117",
        "https://site.web.api.espn.com/apis/v2/scoreboard/other?sport=basketball&league=nba&dates=20261117",
        "https://site.web.api.espn.com/apis/v2/scoreboard/header?sport=basketball&league=nba&dates=20261117&dates=SENTINELDATES",
        "https://site.web.api.espn.com/apis/v2/scoreboard/header?sport=basketball&league=nba&league=nfl&dates=20261117",
        "https://site.web.api.espn.com/apis/v2/scoreboard/header?sport=football&league=nba&dates=20261117",
        "https://site.web.api.espn.com/apis/v2/scoreboard/header?sport=basketball&league=SENTINELLEAGUE&dates=20261117",
        "https://site.web.api.espn.com/apis/v2/scoreboard/header?sport=basketball&dates=20261117",
        "https://site.web.api.espn.com/apis/v2/scoreboard/header?sport=basketball&league=nba&dates=SENTINELDATES",
        "https://site.web.api.espn.com/apis/v2/scoreboard/header?sport=basketball&league=nba&dates=2026111",
        "https://site.web.api.espn.com/apis/v2/scoreboard/header?sport=basketball&league=nba",
        "https://site.api.espn.com/apis/site/v2/sports/basketball/nba/scoreboard?dates=20261117",
    ])
    func requestLabelsRejectProviderAndCredentialPaths(address: String) {
        // The last case is a valid scoreboard address but the typed query is a header query.
        #expect(label(address) == nil, "\(address)")
    }

    @Test func requestLabelsRejectScoreboardMismatches() {
        let cfb = LeagueQuery(sport: .football, leagueSlug: "college-football", endpoint: .siteScoreboard, dates: .perDay)
        let good = "https://site.api.espn.com/apis/site/v2/sports/football/college-football/scoreboard?dates=20261117"
        #expect(label(good, cfb)?.text
            == "site.api.espn.com/apis/site/v2/sports/football/college-football/scoreboard?dates=20261117")
        #expect(label("https://site.api.espn.com/apis/site/v2/sports/football/college-football/scoreboard/SENTINELTOKEN?dates=20261117", cfb) == nil)
        #expect(label("https://site.api.espn.com/apis/site/v2/sports/football/nfl/scoreboard?dates=20261117", cfb) == nil)
        #expect(label("https://site.api.espn.com/apis/site/v2/sports/football/college%2Dfootball/scoreboard?dates=20261117", cfb) == nil)
        #expect(label("https://site.api.espn.com/apis/site/v2/sports/football/college-football/scoreboard?dates=20261117&dates=20261118", cfb) == nil)
        #expect(label("https://site.web.api.espn.com/apis/site/v2/sports/football/college-football/scoreboard?dates=20261117", cfb) == nil)
        let hostile = LeagueQuery(sport: .football, leagueSlug: "../SENTINEL", endpoint: .siteScoreboard)
        #expect(label("https://site.api.espn.com/apis/site/v2/sports/football/../SENTINEL/scoreboard?dates=20261117", hostile) == nil)
    }

    @Test func requestLabelsDropUnapprovedQueryValues() throws {
        let address = "https://site.web.api.espn.com/apis/v2/scoreboard/header?sport=basketball&league=nba&dates=20261117"
            + "&username=SENTINELUSER&password=SENTINELPASS&token=SENTINELTOKEN&auth=SENTINELAUTH&groups=50&limit=500#SENTINELFRAG"
        let text = try #require(label(address)).text
        #expect(text == "site.web.api.espn.com/apis/v2/scoreboard/header?sport=basketball&league=nba&dates=20261117")
        #expect(!text.contains("SENTINEL"))
        let scoreboard = LeagueQuery(sport: .football, leagueSlug: "nfl", endpoint: .siteScoreboard)
        let sb = try #require(label(
            "https://site.api.espn.com/apis/site/v2/sports/football/nfl/scoreboard?dates=20261117&apikey=SENTINELKEY&sport=SENTINELS",
            scoreboard))
        #expect(!sb.text.contains("SENTINEL"))
    }

    // MARK: Whole-path privacy

    @Test func sentinelSecretsNeverAppearInReportsOrEvents() async throws {
        let secretURL = "https://xtream.example.com/live/SENTINELUSER/SENTINELPASS/1.ts?token=SENTINELTOKEN"
        let failing = NSError(
            domain: NSURLErrorDomain, code: NSURLErrorTimedOut,
            userInfo: [
                "NSErrorFailingURLStringKey": secretURL, NSURLErrorFailingURLErrorKey: URL(string: secretURL)!,
                NSLocalizedDescriptionKey: "failed \(secretURL)",
            ])
        let loader = ScriptedScheduleLoader([
            ("league=nba", [.fail(failing)]),
            ("league=nfl", [.ok(Data("SENTINELBODY".utf8))]),
        ])
        let clock = ScheduleTestClock(autoAdvance: true)
        let log = EventLog()
        let result = await client(loader, clock).fetch([nba, nfl], now: now, calendar: calendar, onDiagnostic: { await log.append($0) })
        let report = try #require(result.report)
        var strings = [String(describing: report), String(reflecting: report)]
        for event in await log.events { strings.append(String(describing: event)); strings.append(String(reflecting: event)) }
        for row in report.queries { for attempt in row.attempts { strings.append(attempt.request?.text ?? "") } }
        #expect(strings.count > 4)
        for string in strings {
            #expect(!string.contains("SENTINEL"))
            #expect(!string.contains("xtream"))
        }
    }

    /// Every value reachable by reflection from `value`, depth-first. A stored `Optional` child keeps its dynamic type
    /// name even when nil (`Optional<URL>`), so the type-name walk below also sees nil-valued optional properties.
    ///
    /// Accepted residual: the value walk cannot inspect a nil optional, and the type-name walk only sees what a
    /// fixture instantiates (an unconstructed enum case, or a payload hidden behind `Any`, escapes both). A future
    /// sensitive field must therefore be populated in these fixtures.
    private func storedValues(_ value: Any) -> [Any] {
        [value] + Mirror(reflecting: value).children.flatMap { storedValues($0.value) }
    }

    @Test func diagnosticValuesStoreNoErrorBodyOrAddress() throws {
        let hostile = URL(string: "https://site.web.api.espn.com/apis/v2/scoreboard/header?sport=basketball&league=nba&dates=20261117"
            + "&username=SENTINELUSER&password=SENTINELPASS&token=SENTINELTOKEN")!
        let label = try #require(ScheduleRequestLabel(url: hostile, query: nba))
        // A rejected address yields no label and contributes nothing.
        let rejected = URL(string: "https://xtream.example.com/live/SENTINELUSER/SENTINELPASS/1.ts")!
        #expect(ScheduleRequestLabel(url: rejected, query: nba) == nil)

        let attempt = ScheduleAttemptDiagnostic(
            query: nba, urlIndex: 0, attempt: 1, request: label, outcome: .network, duration: .zero, gameCount: 0,
            timestamp: fixedDate)
        let unlabelled = ScheduleAttemptDiagnostic(
            query: nba, urlIndex: 1, attempt: 1, request: nil, outcome: .timeout, duration: .zero, gameCount: 0,
            timestamp: fixedDate)
        let row = ScheduleQueryDiagnostic(
            query: nba, outcome: .network, attemptsUsed: 1, requestCount: 2, duration: .zero, gameCount: 0,
            timestamp: fixedDate, attempts: [attempt, unlabelled])
        let report = ScheduleFetchReport(queries: [row], timestamp: fixedDate, duration: .zero)
        let events: [ScheduleFetchEvent] = [
            .attemptFinished(attempt), .attemptFinished(unlabelled),
            .retryScheduled(query: nba, urlIndex: 0, timestamp: fixedDate), .queryFinished(row),
        ]

        var values: [Any] = storedValues(report)
        for event in events { values += storedValues(event) }
        #expect(values.count > 20)
        let forbiddenTypeNames = ["URL", "Data", "Error", "NSError", "HTTPURLResponse"]
        var sawLabel = false
        for value in values {
            let typeName = String(reflecting: type(of: value))
            if value is ScheduleRequestLabel {
                // The only allowlisted type: its value must be the canonical sanitized label.
                #expect((value as? ScheduleRequestLabel)?.text == label.text)
                sawLabel = true
                continue
            }
            for forbidden in forbiddenTypeNames { #expect(!typeName.contains(forbidden), "\(typeName)") }
            #expect(!(value is URL) && !(value is URLRequest) && !(value is Data) && !(value is any Error))
            #expect(!(value is NSError) && !(value is HTTPURLResponse))
            if let string = value as? String {
                #expect(!string.contains("SENTINEL"))
                #expect(!string.contains("://"))
            }
        }
        #expect(sawLabel)
        // A sanitized label is host/path plus only sport, league and dates.
        #expect(label.text == "site.web.api.espn.com/apis/v2/scoreboard/header?sport=basketball&league=nba&dates=20261117")
        #expect(!values.contains { String(describing: $0).contains("SENTINEL") })
    }
}
