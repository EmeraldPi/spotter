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

    private actor QueryResultLog {
        private(set) var results: [(LeagueQuery, [Game])] = []
        func append(_ query: LeagueQuery, _ games: [Game]) { results.append((query, games)) }
        func queries() -> [LeagueQuery] { results.map(\.0) }
    }

    private actor FlagBox {
        private(set) var set = false
        func raise() { set = true }
    }

    /// T4: a completed query's games are delivered through `onQueryResult` while a slower query is still held;
    /// completion order does not change the final merged result.
    @Test func completedQueryPublishesIncrementallyWhileSlowerQueryHeld() async throws {
        let loader = ScriptedScheduleLoader([
            ("league=nba", [.ok(try loadFixture("header-nba"))]),
            ("league=nfl", [.ok(try loadFixture("header-nfl"))]),
        ])
        await loader.hold(matching: "league=nfl")
        let log = QueryResultLog()
        let finished = FlagBox()
        let calendar = calendar
        let task = Task {
            let client = ESPNScheduleClient(loader: loader)
            let result = await client.fetch([nba, nfl], now: Date(), calendar: calendar) { _ in } onQueryResult: { query, games in
                await log.append(query, games)
            }
            await finished.raise()
            return result
        }
        var spins = 0
        while await log.queries() != [nba], spins < 20_000 {
            await Task.yield()
            spins += 1
        }
        #expect(await log.queries() == [nba])
        #expect(await finished.set == false)
        let nbaIDs = Set(try ESPNHeaderDecoder.decode(loadFixture("header-nba")).map(\.id))
        let firstGames = await log.results.first?.1 ?? []
        #expect(Set(firstGames.map(\.id)) == nbaIDs)
        await loader.releaseHeld()
        let result = await task.value
        #expect(await log.queries() == [nba, nfl])
        let nflIDs = Set(try ESPNHeaderDecoder.decode(loadFixture("header-nfl")).map(\.id))
        #expect(Set(result.games.map(\.id)).isSuperset(of: nbaIDs.union(nflIDs)))
    }

    /// T4: a multi-URL query's games are combined in deterministic URL order (today's leg wins a shared id).
    @Test func incrementalMultiURLQueryCombinesLegsInURLOrder() async throws {
        let first = try firstGame()
        let loader = ScriptedScheduleLoader([
            ("dates=20261117", [.ok(try variant("VERSION-TODAY", original: first.name))]),
            ("dates=20261118", [.ok(try variant("VERSION-TOMORROW", original: first.name))]),
        ])
        let log = QueryResultLog()
        let perDay = LeagueQuery(sport: .basketball, leagueSlug: "nba", dates: .perDay)
        let now = Date(timeIntervalSince1970: 1_794_934_800)
        _ = await ESPNScheduleClient(loader: loader).fetch([perDay], now: now, calendar: calendar) { _ in } onQueryResult: { query, games in
            await log.append(query, games)
        }
        let games = await log.results.first?.1 ?? []
        #expect(await log.queries() == [perDay])
        #expect(games.filter { $0.id == first.id }.count == 1)
        #expect(games.first { $0.id == first.id }?.name == "VERSION-TODAY")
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

// MARK: - #07 targeted fetch

/// Live Score Freshness #07: planner execution through `ESPNScheduleClient.fetchTargeted`.
/// One request per unique planner key, identity validation by the #04 merge, incremental
/// publication per completed site request, and at most one bounded original poll-query
/// fallback per shared key for still-uncovered eligible targets. Deterministic scripted
/// loader only — no sleeps, no live network. NBA is injected as planner-eligible here to pin
/// execution shapes (production eligibility expanded in #09; see ScheduleRequestPlanningTests).
@Suite(.timeLimit(.minutes(1))) struct ESPNScheduleClientTargetedTests {
    var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        return calendar
    }

    /// 2026-11-17 12:00 New York (header range 20261116-20261119; days 20261117 / 20261118).
    let now = Date(timeIntervalSince1970: 1_794_934_800)
    static let siteRule = "site/v2/sports/basketball/nba/scoreboard"
    static let headerRule = "league=nba"
    static let siteURL =
        "https://site.api.espn.com/apis/site/v2/sports/basketball/nba/scoreboard?dates=20261117&limit=500"
    static let headerURL =
        "https://site.web.api.espn.com/apis/v2/scoreboard/header?sport=basketball&league=nba&dates=20261116-20261119&limit=500"

    struct PayloadGame {
        var id: String
        var awayID: String
        var homeID: String
        var awayScore: String
        var homeScore: String
        var state: String = "in"
        var detail: String = "Q3 5:00"
    }

    private func sitePayload(_ games: [PayloadGame], slug: String = "nba") -> Data {
        let events = games.map { game in
            #"{"id":"\#(game.id)","date":"2026-11-17T19:00:00Z","name":"Away at Home","shortName":"AWY @ HOM","status":{"type":{"state":"\#(game.state)","shortDetail":"Q3","detail":"\#(game.detail)"}},"competitions":[{"competitors":[{"id":"\#(game.awayID)","homeAway":"away","score":"\#(game.awayScore)","team":{"id":"\#(game.awayID)","displayName":"Away Team"}},{"id":"\#(game.homeID)","homeAway":"home","score":"\#(game.homeScore)","team":{"id":"\#(game.homeID)","displayName":"Home Team"}}]}]}"#
        }.joined(separator: ",")
        return Data(
            #"{"leagues":[{"slug":"\#(slug)","name":"NBA","abbreviation":"NBA"}],"events":[\#(events)]}"#.utf8)
    }

    private func headerPayload(_ games: [PayloadGame], slug: String = "nba") -> Data {
        let events = games.map { game in
            #"{"id":"\#(game.id)","date":"2026-11-17T19:00:00Z","name":"Away at Home","shortName":"AWY @ HOM","fullStatus":{"type":{"state":"\#(game.state)","shortDetail":"Q3","detail":"\#(game.detail)"}},"competitors":[{"id":"\#(game.awayID)","homeAway":"away","score":"\#(game.awayScore)","displayName":"Away Team"},{"id":"\#(game.homeID)","homeAway":"home","score":"\#(game.homeScore)","displayName":"Home Team"}]}"#
        }.joined(separator: ",")
        return Data(
            #"{"sports":[{"slug":"basketball","leagues":[{"slug":"\#(slug)","name":"NBA","abbreviation":"NBA","events":[\#(events)]}]}]}"#
                .utf8)
    }

    private func cachedGame(
        _ id: String, awayID: String, homeID: String, awayScore: String, homeScore: String,
        detail: String = "Q3 5:00"
    ) -> Game {
        let league = League(
            id: "basketball/nba", sport: .basketball, slug: "nba", name: "NBA", abbreviation: "NBA")
        func competitor(_ teamID: String, _ score: String, isHome: Bool) -> Competitor {
            Competitor(
                key: TeamKey(leagueID: league.id, teamID: teamID),
                displayName: isHome ? "Home Team" : "Away Team",
                shortName: isHome ? "HOM" : "AWY", abbreviation: isHome ? "HOM" : "AWY",
                location: nil, colorHex: nil, alternateColorHex: nil,
                logoURL: nil, logoDarkURL: nil, score: score, isHome: isHome)
        }
        return Game(
            id: id, league: league,
            startDate: ISO8601DateFormatter().date(from: "2026-11-17T19:00:00Z")!,
            name: "Away at Home", shortName: "AWY @ HOM",
            status: GameStatus(state: .live, shortDetail: "Q3", detail: detail),
            away: competitor(awayID, awayScore, isHome: false),
            home: competitor(homeID, homeScore, isHome: true),
            broadcasts: [])
    }

    private func nbaPlan(ids: [String], start: String = "2026-11-17T19:00:00Z") -> ScheduleRequestPlan {
        ScheduleRequestPlanner.plan(
            targets: ids.map {
                ScheduleRequestPlanner.Target(
                    eventID: $0, sport: .basketball, leagueSlug: "nba",
                    scheduledStart: ISO8601DateFormatter().date(from: start)!)
            },
            calendar: calendar,
            eligibleLeagues: [ScoreboardLeagueKey(sport: .basketball, slug: "nba")])
    }

    private actor TargetedResultLog {
        private(set) var deliveries: [(LeagueQuery, [Game])] = []
        func append(_ query: LeagueQuery, _ games: [Game]) { deliveries.append((query, games)) }
        func delivers() -> [[String]] { deliveries.map { $0.1.map(\.id) } }
    }

    private actor FlagBox {
        private(set) var set = false
        func raise() { set = true }
    }

    private func fetchTargeted(
        loader: ScriptedScheduleLoader, clock: ScheduleTestClock,
        plan: ScheduleRequestPlan, cached: [Game],
        onResult: @escaping @Sendable (LeagueQuery, [Game]) async -> Void = { _, _ in }
    ) async -> ScheduleFetchResult {
        let client = ESPNScheduleClient(
            loader: loader, sleep: { try await clock.sleep($0) },
            timestamp: { Date(timeIntervalSince1970: 0) }, elapsed: { await clock.now })
        return await client.fetchTargeted(
            plan: plan, cachedGames: cached, now: now, calendar: calendar, onQueryResult: onResult)
    }

    private func requestedURLs(_ loader: ScriptedScheduleLoader) async -> [String] {
        await loader.requests.compactMap(\.url?.absoluteString)
    }

    private var game1: PayloadGame {
        PayloadGame(id: "4011", awayID: "29", homeID: "5", awayScore: "90", homeScore: "84")
    }

    private var game2: PayloadGame {
        PayloadGame(id: "4012", awayID: "13", homeID: "17", awayScore: "101", homeScore: "99")
    }

    private func cachedPair() -> [Game] {
        [
            cachedGame("4011", awayID: "29", homeID: "5", awayScore: "90", homeScore: "84"),
            cachedGame("4012", awayID: "13", homeID: "17", awayScore: "101", homeScore: "99"),
        ]
    }

    /// #09 decoded identity/state per enabled slug: synthetic site payloads (shape copied
    /// from the recorded `scoreboard-cfb.json` fixture, labeled synthetic here — not recorded
    /// live samples) decode to the exact league id/slug, team IDs and mapped states.
    /// Unrecognized states (including a postponed state string) map to `.unknown` and are
    /// therefore uncovered downstream (#04/#07 pins), never adopted as live play.
    @Test func sitePayloadsDecodeIdentityAndStatesPerRolloutLeague() throws {
        struct Case {
            var sport: Sport
            var slug: String
            var espnState: String
            var detail: String
            var expected: GameState
        }
        let cases: [Case] = [
            Case(sport: .basketball, slug: "nba", espnState: "in", detail: "Q3 4:30", expected: .live),
            Case(sport: .basketball, slug: "womens-college-basketball", espnState: "in", detail: "Q4 1:58", expected: .live),
            Case(sport: .football, slug: "nfl", espnState: "in", detail: "Q3 12:00", expected: .live),
            Case(sport: .hockey, slug: "nhl", espnState: "in", detail: "2nd Intermission", expected: .live),
            Case(sport: .hockey, slug: "mens-college-hockey", espnState: "pre", detail: "Sat 7:00 PM", expected: .scheduled),
            Case(sport: .baseball, slug: "mlb", espnState: "in", detail: "Bot 5th, 2 outs", expected: .live),
            Case(sport: .football, slug: "nfl", espnState: "post", detail: "Final", expected: .final),
            Case(sport: .baseball, slug: "mlb", espnState: "postponed", detail: "Postponed", expected: .unknown),
            // #09 verifier completion: the remaining four eligible slugs, same identity/state pins.
            Case(sport: .football, slug: "college-football", espnState: "in", detail: "Q3 4:59", expected: .live),
            Case(sport: .basketball, slug: "wnba", espnState: "in", detail: "Q2 1:00", expected: .live),
            Case(sport: .basketball, slug: "mens-college-basketball", espnState: "in", detail: "Q1 7:11", expected: .live),
            Case(sport: .hockey, slug: "womens-college-hockey", espnState: "in", detail: "3rd Period", expected: .live),
        ]
        for entry in cases {
            let payload = PayloadGame(
                id: "777001", awayID: "11", homeID: "22", awayScore: "0", homeScore: "0",
                state: entry.espnState, detail: entry.detail)
            let games = try ESPNScoreboardDecoder.decode(sitePayload([payload], slug: entry.slug), sport: entry.sport)
            #expect(games.count == 1, "\(entry.slug) \(entry.espnState)")
            #expect(games.first?.league.id == "\(entry.sport.rawValue)/\(entry.slug)", "\(entry.slug) league id")
            #expect(games.first?.league.slug == entry.slug, "\(entry.slug) league slug")
            #expect(games.first?.away.key.teamID == "11" && games.first?.home.key.teamID == "22", "\(entry.slug) team IDs")
            #expect(games.first?.status.state == entry.expected, "\(entry.slug) state \(entry.espnState)")
            #expect(games.first?.status.detail == entry.detail, "\(entry.slug) detail")
        }
    }

    @Test func twoGamesOneSiteResponseAndNoFallback() async throws {
        let loader = ScriptedScheduleLoader([(Self.siteRule, [.ok(sitePayload([game1, game2]))])])
        let log = TargetedResultLog()
        let result = await fetchTargeted(
            loader: loader, clock: ScheduleTestClock(autoAdvance: true),
            plan: nbaPlan(ids: ["4011", "4012"]), cached: cachedPair(),
            onResult: { query, games in await log.append(query, games) })

        #expect(await requestedURLs(loader) == [Self.siteURL])
        #expect(await loader.attempts(matching: Self.headerRule) == 0)
        #expect(await log.delivers() == [["4011", "4012"]])
        #expect(Set(result.games.map(\.id)) == ["4011", "4012"])
        let merge = ScheduleMerge.mergingPollWithCoverage(cached: cachedPair(), polled: result.games)
        #expect(merge.coveredIDs == ["4011", "4012"])
        #expect(merge.uncoveredIDs.isEmpty)
        let report = try #require(result.report)
        #expect(report.queries.count == 1)
        #expect(report.queries.first?.outcome == .ok)
        #expect(report.queries.first?.matchedTargetCount == 2)
        #expect(report.queries.first?.missingTargetCount == 0)
        #expect(report.queries.first?.failedTargetCount == 0)
        #expect(report.queries.first?.attempts.first?.request?.text
            == "site.api.espn.com/apis/site/v2/sports/basketball/nba/scoreboard?dates=20261117")
    }

    @Test func partialSiteSuccessPublishesImmediatelyAndFallbackCannotOverwriteCovered() async {
        var newerGame1 = game1
        newerGame1.homeScore = "88"
        newerGame1.detail = "Q3 4:00"
        let loader = ScriptedScheduleLoader([
            (Self.siteRule, [.ok(sitePayload([newerGame1]))]),
            (Self.headerRule, [.ok(headerPayload([game1, game2]))]),  // Older 84 for covered 4011.
        ])
        let log = TargetedResultLog()
        let result = await fetchTargeted(
            loader: loader, clock: ScheduleTestClock(autoAdvance: true),
            plan: nbaPlan(ids: ["4011", "4012"]), cached: cachedPair(),
            onResult: { query, games in await log.append(query, games) })

        // Exact order: site first, then the one shared header fallback.
        #expect(await requestedURLs(loader) == [Self.siteURL, Self.headerURL])
        // Site delivery carried 4011 only; the fallback callback must not re-deliver covered 4011.
        #expect(await log.delivers() == [["4011"], ["4012"]])
        let deliveries = await log.deliveries
        #expect(deliveries.first?.1.first?.home.score == "88")
        // Final batch: site wins for 4011, fallback covers 4012.
        #expect(result.games.first { $0.id == "4011" }?.home.score == "88")
        #expect(result.games.first { $0.id == "4012" }?.home.score == "99")
        let merge = ScheduleMerge.mergingPollWithCoverage(cached: cachedPair(), polled: result.games)
        #expect(merge.coveredIDs == ["4011", "4012"])
        let report = result.report
        #expect(report?.queries.count == 2)
        #expect(report?.queries[safe: 0]?.matchedTargetCount == 1)
        #expect(report?.queries[safe: 0]?.missingTargetCount == 1)
        #expect(report?.queries[safe: 1]?.matchedTargetCount == 1)
        #expect(report?.queries[safe: 1]?.missingTargetCount == 0)
        #expect(report?.queries[safe: 1]?.failedTargetCount == 0)
    }

    @Test func absentIDsInEmpty200FallsBack() async {
        let loader = ScriptedScheduleLoader([
            (Self.siteRule, [.ok(sitePayload([]))]),
            (Self.headerRule, [.ok(headerPayload([game1]))]),
        ])
        let result = await fetchTargeted(
            loader: loader, clock: ScheduleTestClock(autoAdvance: true),
            plan: nbaPlan(ids: ["4011"]), cached: [cachedPair()[0]])

        #expect(await requestedURLs(loader) == [Self.siteURL, Self.headerURL])
        #expect(result.games.map(\.id) == ["4011"])
        // Empty-but-decodable success is `missing`, never a success for the target.
        #expect(result.report?.queries.first?.outcome == .ok)
        #expect(result.report?.queries.first?.matchedTargetCount == 0)
        #expect(result.report?.queries.first?.missingTargetCount == 1)
        #expect(result.report?.queries.first?.failedTargetCount == 0)
    }

    @Test func wrongOpponentSiteIsUncoveredAndFallbackAcceptedByTeamID() async {
        var wrong = game1
        wrong.homeID = "999"
        wrong.homeScore = "99"
        let loader = ScriptedScheduleLoader([
            (Self.siteRule, [.ok(sitePayload([wrong]))]),
            (Self.headerRule, [.ok(headerPayload([game1]))]),
        ])
        let log = TargetedResultLog()
        let result = await fetchTargeted(
            loader: loader, clock: ScheduleTestClock(autoAdvance: true),
            plan: nbaPlan(ids: ["4011"]), cached: [cachedPair()[0]],
            onResult: { query, games in await log.append(query, games) })

        #expect(await requestedURLs(loader) == [Self.siteURL, Self.headerURL])
        // The invalid site copy is withheld; only the validated fallback game is delivered.
        #expect(await log.delivers() == [[], ["4011"]])
        #expect(result.games.first?.home.score == "84")
        let merge = ScheduleMerge.mergingPollWithCoverage(cached: [cachedPair()[0]], polled: result.games)
        #expect(merge.coveredIDs == ["4011"])
        #expect(result.report?.queries.first?.matchedTargetCount == 0)
        #expect(result.report?.queries.first?.missingTargetCount == 1)
    }

    @Test func wrongLeagueSiteFallsBack() async {
        let loader = ScriptedScheduleLoader([
            (Self.siteRule, [.ok(sitePayload([game1], slug: "wnba"))]),
            (Self.headerRule, [.ok(headerPayload([game1]))]),
        ])
        let result = await fetchTargeted(
            loader: loader, clock: ScheduleTestClock(autoAdvance: true),
            plan: nbaPlan(ids: ["4011"]), cached: [cachedPair()[0]])

        #expect(await loader.totalAttempts == 2)
        #expect(result.games.map(\.id) == ["4011"])
        #expect(result.report?.queries.first?.matchedTargetCount == 0)
    }

    @Test func unknownStateSiteFallsBack() async {
        var unknown = game1
        unknown.state = "bogus"
        let loader = ScriptedScheduleLoader([
            (Self.siteRule, [.ok(sitePayload([unknown]))]),
            (Self.headerRule, [.ok(headerPayload([game1]))]),
        ])
        let result = await fetchTargeted(
            loader: loader, clock: ScheduleTestClock(autoAdvance: true),
            plan: nbaPlan(ids: ["4011"]), cached: [cachedPair()[0]])

        #expect(await loader.totalAttempts == 2)
        #expect(result.games.map(\.id) == ["4011"])
        #expect(result.report?.queries.first?.matchedTargetCount == 0)
        #expect(result.report?.queries.first?.missingTargetCount == 1)
    }

    @Test func malformedSiteFallsBackWithoutRetry() async {
        let clock = ScheduleTestClock(autoAdvance: true)
        let loader = ScriptedScheduleLoader([
            (Self.siteRule, [.ok(Data(#"{"oops":"#.utf8))]),
            (Self.headerRule, [.ok(headerPayload([game1]))]),
        ])
        let result = await fetchTargeted(
            loader: loader, clock: clock,
            plan: nbaPlan(ids: ["4011"]), cached: [cachedPair()[0]])

        #expect(await loader.attempts(matching: Self.siteRule) == 1)
        #expect(await loader.totalAttempts == 2)
        #expect(await clock.sleeps.isEmpty)
        #expect(result.games.map(\.id) == ["4011"])
        #expect(result.report?.queries.first?.outcome == .decode)
        #expect(result.report?.queries.first?.failedTargetCount == 1)
    }

    @Test func timeoutSiteRetriesOnceThenFallsBack() async {
        let clock = ScheduleTestClock(autoAdvance: true)
        let loader = ScriptedScheduleLoader([
            (Self.siteRule, [.fail(URLError(.timedOut))]),
            (Self.headerRule, [.ok(headerPayload([game1]))]),
        ])
        let result = await fetchTargeted(
            loader: loader, clock: clock,
            plan: nbaPlan(ids: ["4011"]), cached: [cachedPair()[0]])

        #expect(await loader.attempts(matching: Self.siteRule) == 2)
        #expect(await clock.sleeps == [.seconds(2)])
        #expect(await loader.totalAttempts == 3)
        #expect(result.games.map(\.id) == ["4011"])
        #expect(result.report?.queries.first?.outcome == .timeout)
        #expect(result.report?.queries.first?.attemptsUsed == 2)
        #expect(result.report?.queries.first?.failedTargetCount == 1)
    }

    @Test(arguments: [500, 503])
    func fiveXXSiteRetriesOnceThenFallsBack(status: Int) async {
        let clock = ScheduleTestClock(autoAdvance: true)
        let loader = ScriptedScheduleLoader([
            (Self.siteRule, [.ok(Data(), status: status)]),
            (Self.headerRule, [.ok(headerPayload([game1]))]),
        ])
        let result = await fetchTargeted(
            loader: loader, clock: clock,
            plan: nbaPlan(ids: ["4011"]), cached: [cachedPair()[0]])

        #expect(await loader.attempts(matching: Self.siteRule) == 2)
        #expect(await clock.sleeps == [.seconds(2)])
        #expect(await loader.totalAttempts == 3)
        #expect(result.games.map(\.id) == ["4011"])
        #expect(result.report?.queries.first?.outcome == .httpStatus(status))
    }

    @Test func rateLimitedSiteNeverFallsBack() async {
        let clock = ScheduleTestClock(autoAdvance: true)
        let loader = ScriptedScheduleLoader([
            (Self.siteRule, [.ok(Data(), status: 429)]),
            (Self.headerRule, [.ok(headerPayload([game1]))]),
        ])
        let log = TargetedResultLog()
        let result = await fetchTargeted(
            loader: loader, clock: clock,
            plan: nbaPlan(ids: ["4011"]), cached: [cachedPair()[0]],
            onResult: { query, games in await log.append(query, games) })

        #expect(await requestedURLs(loader) == [Self.siteURL])
        #expect(await clock.sleeps.isEmpty)
        #expect(result.games.isEmpty)
        #expect(await log.delivers() == [[]])
        #expect(result.report?.queries.first?.outcome == .httpStatus(429))
        #expect(result.report?.queries.first?.failedTargetCount == 1)
        // Cached data is kept: an empty batch merges as a no-op.
        #expect(ScheduleMerge.mergingPoll(cached: [cachedPair()[0]], polled: result.games) == [cachedPair()[0]])
    }

    @Test func offlineSiteNeverFallsBack() async {
        let clock = ScheduleTestClock(autoAdvance: true)
        let loader = ScriptedScheduleLoader([
            (Self.siteRule, [.fail(URLError(.notConnectedToInternet))]),
            (Self.headerRule, [.ok(headerPayload([game1]))]),
        ])
        let result = await fetchTargeted(
            loader: loader, clock: clock,
            plan: nbaPlan(ids: ["4011"]), cached: [cachedPair()[0]])

        #expect(await requestedURLs(loader) == [Self.siteURL])
        #expect(await clock.sleeps.isEmpty)
        #expect(result.games.isEmpty)
        #expect(result.report?.queries.first?.outcome == .network)
        #expect(result.report?.queries.first?.failedTargetCount == 1)
    }

    @Test func preCancelledTargetedFetchMakesNoRequestsAndNoFallback() async {
        let loader = ScriptedScheduleLoader([(Self.siteRule, [.ok(sitePayload([game1]))])])
        let clock = ScheduleTestClock(autoAdvance: true)
        let client = ESPNScheduleClient(loader: loader, sleep: { try await clock.sleep($0) })
        let plan = nbaPlan(ids: ["4011"])
        let cached = [cachedPair()[0]]
        let now = now
        let calendar = calendar
        let result = await Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return await client.fetchTargeted(plan: plan, cachedGames: cached, now: now, calendar: calendar)
        }.value

        #expect(await loader.totalAttempts == 0)
        #expect(result.games.isEmpty)
    }

    @Test func unchangedValidSiteDataIsCoveredWithNoFallbackAndNoChurn() async {
        // Sides reversed in the payload, identical play by team: valid and unchanged.
        let swapped = PayloadGame(
            id: "4011", awayID: "5", homeID: "29", awayScore: "84", homeScore: "90")
        let loader = ScriptedScheduleLoader([(Self.siteRule, [.ok(sitePayload([swapped]))])])
        let cached = [cachedPair()[0]]
        let result = await fetchTargeted(
            loader: loader, clock: ScheduleTestClock(autoAdvance: true),
            plan: nbaPlan(ids: ["4011"]), cached: cached)

        #expect(await requestedURLs(loader) == [Self.siteURL])
        #expect(result.games.count == 1)
        // Unchanged valid data merges to the cached game exactly (no revision churn downstream).
        #expect(ScheduleMerge.mergingPoll(cached: cached, polled: result.games) == cached)
        #expect(result.report?.queries.first?.matchedTargetCount == 1)
    }

    @Test func bothFeedsFailKeepsCachedWithOneClientCoverageOutcome() async {
        var wrong = game1
        wrong.homeID = "999"
        let clock = ScheduleTestClock(autoAdvance: true)
        let loader = ScriptedScheduleLoader([
            (Self.siteRule, [.ok(sitePayload([wrong]))]),
            (Self.headerRule, [.ok(Data(), status: 503)]),
        ])
        let cached = [cachedPair()[0]]
        let result = await fetchTargeted(
            loader: loader, clock: clock,
            plan: nbaPlan(ids: ["4011"]), cached: cached)

        // Site once (uncovered), fallback twice (one request, existing 5xx retry).
        #expect(await loader.totalAttempts == 3)
        #expect(result.games.isEmpty)
        #expect(ScheduleMerge.mergingPoll(cached: cached, polled: result.games) == cached)
        // Exactly one target, counted missing on the site row and failed on the fallback row;
        // matched nowhere. The store turns that single uncovered target into one poll miss.
        #expect(result.report?.queries.count == 2)
        #expect(result.report?.queries[safe: 0]?.missingTargetCount == 1)
        #expect(result.report?.queries[safe: 1]?.outcome == .httpStatus(503))
        #expect(result.report?.queries[safe: 1]?.failedTargetCount == 1)
        #expect(result.report?.queries.allSatisfy { $0.matchedTargetCount == 0 } == true)
    }

    @Test func adjacentDateKeysAreBoundedAndCoveredBySecondDate() async {
        // 23:30 EST start plans both slate dates (planner bound: at most two per target).
        let plan = nbaPlan(ids: ["4011"], start: "2026-11-18T04:30:00Z")
        #expect(plan.requests.map(\.date) == ["20261117", "20261118"])
        let loader = ScriptedScheduleLoader([
            ("dates=20261117", [.ok(sitePayload([]))]),
            ("dates=20261118", [.ok(sitePayload([game1]))]),
            (Self.headerRule, [.ok(headerPayload([game1]))]),
        ])
        let result = await fetchTargeted(
            loader: loader, clock: ScheduleTestClock(autoAdvance: true),
            plan: plan, cached: [cachedPair()[0]])

        #expect(await loader.totalAttempts == 2)
        #expect(await loader.attempts(matching: Self.headerRule) == 0)
        let urls = await requestedURLs(loader)
        #expect(Set(urls).count == 2)
        #expect(urls.allSatisfy { $0.contains("site/v2/sports/basketball/nba/scoreboard") })
        #expect(result.games.map(\.id) == ["4011"])
        #expect(result.report?.queries.count == 2)
        #expect(result.report?.queries.allSatisfy { $0.requestCount == 1 } == true)
    }

    @Test func fastSiteRequestPublishesWhileAdjacentDateHeld() async {
        let plan = ScheduleRequestPlanner.plan(
            targets: [
                ScheduleRequestPlanner.Target(
                    eventID: "4011", sport: .basketball, leagueSlug: "nba",
                    scheduledStart: ISO8601DateFormatter().date(from: "2026-11-17T19:00:00Z")!),
                ScheduleRequestPlanner.Target(
                    eventID: "4012", sport: .basketball, leagueSlug: "nba",
                    scheduledStart: ISO8601DateFormatter().date(from: "2026-11-18T19:00:00Z")!),
            ],
            calendar: calendar,
            eligibleLeagues: [ScoreboardLeagueKey(sport: .basketball, slug: "nba")])
        #expect(plan.requests.map(\.date) == ["20261117", "20261118"])
        let loader = ScriptedScheduleLoader([
            ("dates=20261117", [.ok(sitePayload([game1]))]),
            ("dates=20261118", [.ok(sitePayload([game2]))]),
        ])
        await loader.hold(matching: "dates=20261118")
        let log = TargetedResultLog()
        let finished = FlagBox()
        let task = Task {
            let result = await fetchTargeted(
                loader: loader, clock: ScheduleTestClock(autoAdvance: true),
                plan: plan, cached: cachedPair(),
                onResult: { query, games in await log.append(query, games) })
            await finished.raise()
            return result
        }
        var spins = 0
        while await log.delivers() != [["4011"]], spins < 20_000 {
            await Task.yield()
            spins += 1
        }
        #expect(await log.delivers() == [["4011"]])
        #expect(await finished.set == false)
        await loader.releaseHeld()
        let result = await task.value
        #expect(await loader.totalAttempts == 2)
        #expect(Set(result.games.map(\.id)) == ["4011", "4012"])
        #expect(await log.delivers() == [["4011"], ["4012"]])
    }

    @Test func targetedFetchWithNoSiteRequestsUsesOriginalPollQuery() async {
        // No site requests (eligibility emptied; NBA is default-eligible since #09): the
        // original poll query runs once, byte-for-byte the pre-targeted path.
        let plan = ScheduleRequestPlanner.plan(
            targets: [
                ScheduleRequestPlanner.Target(
                    eventID: "4011", sport: .basketball, leagueSlug: "nba",
                    scheduledStart: ISO8601DateFormatter().date(from: "2026-11-17T19:00:00Z")!)
            ],
            calendar: calendar, eligibleLeagues: [])
        #expect(plan.requests.isEmpty)
        let loader = ScriptedScheduleLoader([(Self.headerRule, [.ok(headerPayload([game1]))])])
        let result = await fetchTargeted(
            loader: loader, clock: ScheduleTestClock(autoAdvance: true),
            plan: plan, cached: [cachedPair()[0]])

        #expect(await requestedURLs(loader) == [Self.headerURL])
        #expect(result.games.map(\.id) == ["4011"])
        #expect(result.report?.queries.first?.matchedTargetCount == 1)
    }

    // MARK: - #10 soccer targeted fetch and decoding (default eligibility)

    static let soccerSiteRule = "site/v2/sports/soccer/eng.1/scoreboard"
    static let soccerHeaderRule = "league=eng.1"
    static let soccerSiteURL =
        "https://site.api.espn.com/apis/site/v2/sports/soccer/eng.1/scoreboard?dates=20261215&limit=500"
    static let soccerHeaderURL =
        "https://site.web.api.espn.com/apis/v2/scoreboard/header?sport=soccer&league=eng.1&dates=20261116-20261119&limit=500"

    private struct SoccerPayloadGame {
        var id: String
        var awayID: String
        var homeID: String
        var awayScore: String
        var homeScore: String
        var state: String = "in"
        var detail: String = "39'"
    }

    private func soccerSitePayload(_ games: [SoccerPayloadGame]) -> Data {
        let events = games.map { game in
            #"{"id":"\#(game.id)","date":"2026-12-15T19:00:00Z","name":"Away at Home","shortName":"AWY @ HOM","status":{"type":{"state":"\#(game.state)","shortDetail":"\#(game.detail)","detail":"\#(game.detail)"}},"competitions":[{"competitors":[{"id":"\#(game.awayID)","homeAway":"away","score":"\#(game.awayScore)","team":{"id":"\#(game.awayID)","displayName":"Away Team"}},{"id":"\#(game.homeID)","homeAway":"home","score":"\#(game.homeScore)","team":{"id":"\#(game.homeID)","displayName":"Home Team"}}]}]}"#
        }.joined(separator: ",")
        return Data(#"{"leagues":[{"slug":"eng.1","name":"Premier League","abbreviation":"EPL"}],"events":[\#(events)]}"#.utf8)
    }

    private func soccerHeaderPayload(_ games: [SoccerPayloadGame]) -> Data {
        let events = games.map { game in
            #"{"id":"\#(game.id)","date":"2026-12-15T19:00:00Z","name":"Away at Home","shortName":"AWY @ HOM","fullStatus":{"type":{"state":"\#(game.state)","shortDetail":"\#(game.detail)","detail":"\#(game.detail)"}},"competitors":[{"id":"\#(game.awayID)","homeAway":"away","score":"\#(game.awayScore)","displayName":"Away Team"},{"id":"\#(game.homeID)","homeAway":"home","score":"\#(game.homeScore)","displayName":"Home Team"}]}"#
        }.joined(separator: ",")
        return Data(#"{"sports":[{"slug":"soccer","leagues":[{"slug":"eng.1","name":"Premier League","abbreviation":"EPL","events":[\#(events)]}]}]}"#.utf8)
    }

    private func cachedSoccerGame(
        _ id: String, awayID: String, homeID: String, awayScore: String, homeScore: String,
        detail: String = "39'", state: GameState = .live,
        broadcasts: [Broadcast] = []
    ) -> Game {
        let league = League(id: "soccer/eng.1", sport: .soccer, slug: "eng.1", name: "Premier League", abbreviation: "EPL")
        func competitor(_ teamID: String, _ score: String, isHome: Bool) -> Competitor {
            Competitor(
                key: TeamKey(leagueID: league.id, teamID: teamID),
                displayName: isHome ? "Home Team" : "Away Team",
                shortName: isHome ? "HOM" : "AWY", abbreviation: isHome ? "HOM" : "AWY",
                location: nil, colorHex: nil, alternateColorHex: nil,
                logoURL: isHome ? URL(string: "https://example.invalid/home.png") : nil,
                logoDarkURL: nil, score: score, isHome: isHome)
        }
        return Game(
            id: id, league: league,
            startDate: ISO8601DateFormatter().date(from: "2026-12-15T19:00:00Z")!,
            name: "Away at Home", shortName: "AWY @ HOM",
            status: GameStatus(state: state, shortDetail: detail, detail: detail),
            away: competitor(awayID, awayScore, isHome: false),
            home: competitor(homeID, homeScore, isHome: true),
            broadcasts: broadcasts)
    }

    /// Default eligibility (#10): no injection — `eng.1` plans onto the site endpoint.
    private func soccerPlan(ids: [String]) -> ScheduleRequestPlan {
        ScheduleRequestPlanner.plan(
            targets: ids.map {
                ScheduleRequestPlanner.Target(
                    eventID: $0, sport: .soccer, leagueSlug: "eng.1",
                    scheduledStart: ISO8601DateFormatter().date(from: "2026-12-15T19:00:00Z")!)
            },
            calendar: calendar)
    }

    private var soccerBroadcasts: [Broadcast] {
        [Broadcast(name: "Sky Sports", shortName: "SKY", callLetters: nil, slug: "sky", medium: .tv, isNational: false, priority: 1)]
    }

    /// #10 Bradford pattern through the targeted fetch: cached live 39' 0-2 (synthetic
    /// stand-in teams in this suite) vs a site FT 0-5 covering both games of the
    /// competition/date in ONE deduped request — no fallback, correct team IDs, and the
    /// cached broadcasts/logo survive the merge (broadcast/channel matches stay intact).
    @Test func soccerSiteFTAcceptedForBradfordPairInOneDedupedRequest() async {
        let cached = [
            cachedSoccerGame("401932185", awayID: "902", homeID: "901", awayScore: "2", homeScore: "0", broadcasts: soccerBroadcasts),
            cachedSoccerGame("401932186", awayID: "903", homeID: "904", awayScore: "1", homeScore: "1"),
        ]
        let ft = SoccerPayloadGame(id: "401932185", awayID: "902", homeID: "901", awayScore: "5", homeScore: "0", state: "post", detail: "FT")
        let second = SoccerPayloadGame(id: "401932186", awayID: "903", homeID: "904", awayScore: "1", homeScore: "1", detail: "40'")
        let loader = ScriptedScheduleLoader([(Self.soccerSiteRule, [.ok(soccerSitePayload([ft, second]))])])
        let log = TargetedResultLog()
        let result = await fetchTargeted(
            loader: loader, clock: ScheduleTestClock(autoAdvance: true),
            plan: soccerPlan(ids: ["401932185", "401932186"]), cached: cached,
            onResult: { query, games in await log.append(query, games) })

        #expect(await requestedURLs(loader) == [Self.soccerSiteURL])
        #expect(await loader.attempts(matching: Self.soccerHeaderRule) == 0)
        #expect(await log.delivers() == [["401932185", "401932186"]])
        let merge = ScheduleMerge.mergingPollWithCoverage(cached: cached, polled: result.games)
        #expect(merge.coveredIDs == ["401932185", "401932186"] && merge.uncoveredIDs.isEmpty)
        let bradford = merge.games.first { $0.id == "401932185" }
        #expect(bradford?.status.state == .final && bradford?.status.detail == "FT")
        #expect(bradford?.home.score == "0" && bradford?.away.score == "5")
        #expect(bradford?.home.key.teamID == "901" && bradford?.away.key.teamID == "902")
        #expect(bradford?.broadcasts == soccerBroadcasts)
        #expect(bradford?.home.logoURL == cached[0].home.logoURL)
        #expect(result.report?.queries.first?.matchedTargetCount == 2)
    }

    /// #10 Colombia pattern through the targeted fetch (synthetic teams): discovery/
    /// league halftime vs site 86' at the same score — the clock-only advance is accepted,
    /// published (delivered) and covered with no fallback; a stoppage-time clock adopts
    /// as opaque display and stays live; a stationary halftime clock is valid unchanged
    /// covered data (no fallback, merge no-op); then site FT is accepted directly.
    @Test func soccerClockOnlyStoppageHalftimeAndFTAdvanceThroughSite() async {
        let halftimeCached = cachedSoccerGame("7041", awayID: "11", homeID: "22", awayScore: "1", homeScore: "1", detail: "45'")
        // Stationary halftime clock: valid unchanged, covered, no fallback.
        let htLoader = ScriptedScheduleLoader([(Self.soccerSiteRule, [.ok(soccerSitePayload([
            SoccerPayloadGame(id: "7041", awayID: "11", homeID: "22", awayScore: "1", homeScore: "1", detail: "45'")
        ]))])])
        let htResult = await fetchTargeted(loader: htLoader, clock: ScheduleTestClock(autoAdvance: true), plan: soccerPlan(ids: ["7041"]), cached: [halftimeCached])
        #expect(await requestedURLs(htLoader) == [Self.soccerSiteURL])
        #expect(ScheduleMerge.mergingPoll(cached: [halftimeCached], polled: htResult.games) == [halftimeCached])
        #expect(htResult.report?.queries.first?.matchedTargetCount == 1)
        // Clock-only advance to 86' at the same score.
        let advLoader = ScriptedScheduleLoader([(Self.soccerSiteRule, [.ok(soccerSitePayload([
            SoccerPayloadGame(id: "7041", awayID: "11", homeID: "22", awayScore: "1", homeScore: "1", detail: "86'")
        ]))])])
        let advResult = await fetchTargeted(loader: advLoader, clock: ScheduleTestClock(autoAdvance: true), plan: soccerPlan(ids: ["7041"]), cached: [halftimeCached])
        #expect(await advLoader.attempts(matching: Self.soccerHeaderRule) == 0)
        let advanced = ScheduleMerge.mergingPoll(cached: [halftimeCached], polled: advResult.games).first { $0.id == "7041" }
        #expect(advanced?.status.state == .live && advanced?.status.detail == "86'")
        #expect(advanced?.away.score == "1" && advanced?.home.score == "1")
        // Stoppage time stays live; FT is never inferred from the clock or wall time.
        let stopLoader = ScriptedScheduleLoader([(Self.soccerSiteRule, [.ok(soccerSitePayload([
            SoccerPayloadGame(id: "7041", awayID: "11", homeID: "22", awayScore: "1", homeScore: "1", detail: "90+3'")
        ]))])])
        let stopResult = await fetchTargeted(loader: stopLoader, clock: ScheduleTestClock(autoAdvance: true), plan: soccerPlan(ids: ["7041"]), cached: [halftimeCached])
        let stopped = ScheduleMerge.mergingPoll(cached: [halftimeCached], polled: stopResult.games).first { $0.id == "7041" }
        #expect(stopped?.status.state == .live && stopped?.status.detail == "90+3'")
        // Site FT accepted on its own payload, before/without any header copy.
        let ftLoader = ScriptedScheduleLoader([(Self.soccerSiteRule, [.ok(soccerSitePayload([
            SoccerPayloadGame(id: "7041", awayID: "11", homeID: "22", awayScore: "2", homeScore: "1", state: "post", detail: "FT")
        ]))])])
        let ftResult = await fetchTargeted(loader: ftLoader, clock: ScheduleTestClock(autoAdvance: true), plan: soccerPlan(ids: ["7041"]), cached: [halftimeCached])
        #expect(await ftLoader.attempts(matching: Self.soccerHeaderRule) == 0)
        let final = ScheduleMerge.mergingPoll(cached: [halftimeCached], polled: ftResult.games).first { $0.id == "7041" }
        #expect(final?.status.state == .final && final?.away.score == "2" && final?.home.score == "1")
    }

    /// #10 precedence: the site leg covers Bradford with FT while the second game is
    /// missing from the site response; the one bounded header fallback then covers only
    /// the second game — its stale live Bradford copy (39' 0-2) is excluded from the
    /// fallback delivery and cannot overwrite the accepted final in the final batch.
    @Test func soccerSiteFTIsTerminalAgainstStaleFallbackCopy() async {
        let cached = [
            cachedSoccerGame("401932185", awayID: "902", homeID: "901", awayScore: "2", homeScore: "0"),
            cachedSoccerGame("401932186", awayID: "903", homeID: "904", awayScore: "1", homeScore: "1"),
        ]
        let ft = SoccerPayloadGame(id: "401932185", awayID: "902", homeID: "901", awayScore: "5", homeScore: "0", state: "post", detail: "FT")
        let staleBradford = SoccerPayloadGame(id: "401932185", awayID: "902", homeID: "901", awayScore: "2", homeScore: "0", detail: "39'")
        let secondAdvance = SoccerPayloadGame(id: "401932186", awayID: "903", homeID: "904", awayScore: "1", homeScore: "1", detail: "40'")
        let loader = ScriptedScheduleLoader([
            (Self.soccerSiteRule, [.ok(soccerSitePayload([ft]))]),
            (Self.soccerHeaderRule, [.ok(soccerHeaderPayload([staleBradford, secondAdvance]))]),
        ])
        let log = TargetedResultLog()
        let result = await fetchTargeted(
            loader: loader, clock: ScheduleTestClock(autoAdvance: true),
            plan: soccerPlan(ids: ["401932185", "401932186"]), cached: cached,
            onResult: { query, games in await log.append(query, games) })

        #expect(await requestedURLs(loader) == [Self.soccerSiteURL, Self.soccerHeaderURL])
        #expect(await log.delivers() == [["401932185"], ["401932186"]])
        #expect(result.games.first { $0.id == "401932185" }?.status.state == .final)
        #expect(result.games.first { $0.id == "401932185" }?.away.score == "5")
        let merge = ScheduleMerge.mergingPollWithCoverage(cached: cached, polled: result.games)
        #expect(merge.games.first { $0.id == "401932185" }?.status.state == .final)
        #expect(merge.games.first { $0.id == "401932185" }?.status.detail == "FT")
        #expect(merge.games.first { $0.id == "401932185" }?.away.score == "5")
        #expect(merge.coveredIDs == ["401932185", "401932186"])
    }

    /// #10 missing-target recovery: an empty decodable site 200 covers nothing, so exactly
    /// one bounded original header poll query runs and recovers the target by team ID.
    @Test func soccerMissingIDInEmptySite200RecoversViaBoundedFallback() async {
        let cached = cachedSoccerGame("401932185", awayID: "902", homeID: "901", awayScore: "2", homeScore: "0")
        let recovered = SoccerPayloadGame(id: "401932185", awayID: "902", homeID: "901", awayScore: "3", homeScore: "0", detail: "68'")
        let loader = ScriptedScheduleLoader([
            (Self.soccerSiteRule, [.ok(soccerSitePayload([]))]),
            (Self.soccerHeaderRule, [.ok(soccerHeaderPayload([recovered]))]),
        ])
        let result = await fetchTargeted(loader: loader, clock: ScheduleTestClock(autoAdvance: true), plan: soccerPlan(ids: ["401932185"]), cached: [cached])
        #expect(await requestedURLs(loader) == [Self.soccerSiteURL, Self.soccerHeaderURL])
        let merge = ScheduleMerge.mergingPollWithCoverage(cached: [cached], polled: result.games)
        #expect(merge.coveredIDs == ["401932185"])
        #expect(merge.games.first { $0.id == "401932185" }?.away.score == "3")
        #expect(merge.games.first { $0.id == "401932185" }?.status.detail == "68'")
    }

    /// #10 postponement: an unmodelled `postponed` state string decodes to `.unknown` and
    /// is uncovered at the targeted seam (site row matched 0 / missing 1), so the bounded
    /// fallback runs and its valid copy is accepted instead.
    @Test func soccerPostponedSiteStateIsUncoveredAndFallsBack() async {
        let cached = cachedSoccerGame("7041", awayID: "11", homeID: "22", awayScore: "1", homeScore: "1", detail: "86'")
        let postponed = SoccerPayloadGame(id: "7041", awayID: "11", homeID: "22", awayScore: "1", homeScore: "1", state: "postponed", detail: "Postponed")
        let valid = SoccerPayloadGame(id: "7041", awayID: "11", homeID: "22", awayScore: "1", homeScore: "1", detail: "87'")
        let loader = ScriptedScheduleLoader([
            (Self.soccerSiteRule, [.ok(soccerSitePayload([postponed]))]),
            (Self.soccerHeaderRule, [.ok(soccerHeaderPayload([valid]))]),
        ])
        let result = await fetchTargeted(loader: loader, clock: ScheduleTestClock(autoAdvance: true), plan: soccerPlan(ids: ["7041"]), cached: [cached])
        #expect(await loader.totalAttempts == 2)
        #expect(result.report?.queries.first?.matchedTargetCount == 0)
        #expect(result.report?.queries.first?.missingTargetCount == 1)
        #expect(result.games.first { $0.id == "7041" }?.status.detail == "87'")
    }

    /// #10 unverified slug at the execution seam: under default eligibility a
    /// `uefa.champions_league` target plans no site request, so the targeted fetch runs
    /// exactly its original header poll query (coherent fallback path, no `/sports/` URL).
    @Test func soccerUnverifiedSlugTargetedFetchUsesHeaderPollOnly() async {
        let plan = ScheduleRequestPlanner.plan(
            targets: [ScheduleRequestPlanner.Target(eventID: "7042", sport: .soccer, leagueSlug: "uefa.champions_league", scheduledStart: ISO8601DateFormatter().date(from: "2026-12-15T19:00:00Z")!)],
            calendar: calendar)
        #expect(plan.requests.isEmpty)
        let loader = ScriptedScheduleLoader([("league=uefa.champions_league", [.ok(soccerHeaderPayload([
            SoccerPayloadGame(id: "7042", awayID: "11", homeID: "22", awayScore: "1", homeScore: "0", detail: "41'")
        ]))])])
        let result = await fetchTargeted(loader: loader, clock: ScheduleTestClock(autoAdvance: true), plan: plan, cached: [cachedSoccerGame("7042", awayID: "11", homeID: "22", awayScore: "1", homeScore: "0")])
        let urls = await requestedURLs(loader)
        #expect(urls.count == 1)
        #expect(urls.first?.contains("/sports/") == false)
        #expect(urls.first?.contains("league=uefa.champions_league") == true)
        #expect(result.games.map(\.id) == ["7042"])
    }

    /// #10 decoder pins from the synthetic site fixtures (labeled synthetic in the #10 odd
    /// doc \u{2014} team IDs/event shapes are stand-ins, states/details are the ticket\u{2019}s):
    /// `eng.1` FT + live pair decode with exact league/team identity and preserved detail;
    /// both shootout events decode `post`/`FT-Pens` verbatim with regulation scores 1-1 \u{2014}
    /// the synthetic shootout tally fields in the payload are never summed into the scores
    /// and no winner is fabricated (the model carries no shootout fields).
    @Test func soccerSiteFixturesDecodeIdentityStatesAndShootoutDetail() throws {
        let eng1 = try ESPNScoreboardDecoder.decode(loadFixture("scoreboard-soccer-eng1"), sport: .soccer)
        #expect(eng1.count == 2)
        let bradford = eng1.first { $0.id == "401932185" }
        #expect(bradford?.league.id == "soccer/eng.1" && bradford?.league.slug == "eng.1")
        #expect(bradford?.home.key.teamID == "901" && bradford?.away.key.teamID == "902")
        #expect(bradford?.home.displayName == "Bradford" && bradford?.away.displayName == "Manchester City")
        #expect(bradford?.status.state == .final && bradford?.status.shortDetail == "FT")
        #expect(bradford?.status.detail == "Full Time")
        #expect(bradford?.home.score == "0" && bradford?.away.score == "5")
        let second = eng1.first { $0.id == "401932186" }
        #expect(second?.status.state == .live && second?.status.detail == "40'")
        #expect(second?.home.score == "1" && second?.away.score == "1")

        let shootout = try ESPNScoreboardDecoder.decode(loadFixture("scoreboard-soccer-shootout"), sport: .soccer)
        #expect(shootout.count == 2)
        for eventID in ["401938072", "401938087"] {
            let game = shootout.first { $0.id == eventID }
            #expect(game?.status.state == .final, "\(eventID) final")
            #expect(game?.status.shortDetail == "FT-Pens", "\(eventID) shortDetail preserved")
            #expect(game?.status.detail == "Full Time - Penalties", "\(eventID) detail preserved")
            #expect(game?.home.score == "1" && game?.away.score == "1", "\(eventID) regulation goals only; tallies never summed")
        }
    }

    // MARK: #16 soccer rollout decoder pins and bounded fallback

    /// #16 decoder pins from minimized RECORDINGs of the Athena sweep (2026-12-18,
    /// `~/athena-sweep/site-*.json`): fields stripped to the decoder surface, event
    /// IDs/teams/kickoffs/status verbatim — NOT synthetic reconstructions.
    /// fra.coupe_de_france: live `Pens` 1–1 (401937562) and final `FT-Pens` 2–2
    /// (401937597) decode with regulation scores only. crc.1: `STATUS_POSTPONED`
    /// (`post`) decodes `.final`/`Postponed` 0–0. aus.1 slate event: scheduled
    /// 2026-12-19T04:00Z filed under the 20261218 slate (see planner cohort pins).
    @Test func sweepFixturesDecodePensPostponedAndSlateEvent() throws {
        let fra = try ESPNScoreboardDecoder.decode(loadFixture("scoreboard-soccer-fra-coupe-pens"), sport: .soccer)
        #expect(fra.count == 2)
        let livePens = fra.first { $0.id == "401937562" }
        #expect(livePens?.league.slug == "fra.coupe_de_france")
        #expect(livePens?.status.state == .live && livePens?.status.shortDetail == "Pens" && livePens?.status.detail == "Penalties")
        #expect(livePens?.home.key.teamID == "7730" && livePens?.away.key.teamID == "21306")
        #expect(livePens?.home.score == "1" && livePens?.away.score == "1", "live Pens regulation score")
        let ftPens = fra.first { $0.id == "401937597" }
        #expect(ftPens?.status.state == .final && ftPens?.status.shortDetail == "FT-Pens" && ftPens?.status.detail == "FT-Pens")
        #expect(ftPens?.home.key.teamID == "3243" && ftPens?.away.key.teamID == "9009")
        #expect(ftPens?.home.score == "2" && ftPens?.away.score == "2", "FT-Pens regulation goals only; tallies never summed")

        let crc = try ESPNScoreboardDecoder.decode(loadFixture("scoreboard-soccer-crc-postponed"), sport: .soccer)
        #expect(crc.count == 1)
        let postponed = crc.first { $0.id == "401915248" }
        #expect(postponed?.league.slug == "crc.1")
        #expect(postponed?.status.state == .final && postponed?.status.shortDetail == "Postponed")
        #expect(postponed?.home.key.teamID == "20705" && postponed?.away.key.teamID == "2057")
        #expect(postponed?.home.score == "0" && postponed?.away.score == "0")

        let aus = try ESPNScoreboardDecoder.decode(loadFixture("scoreboard-soccer-aus-slate"), sport: .soccer)
        #expect(aus.count == 1)
        let slate = aus.first { $0.id == "401892121" }
        #expect(slate?.league.slug == "aus.1")
        #expect(slate?.status.state == .scheduled)
        #expect(slate?.startDate == ISO8601DateFormatter().date(from: "2026-12-19T04:00:00Z"))
        #expect(slate?.home.key.teamID == "8352" && slate?.away.key.teamID == "22344")
    }

    private func slugSitePayload(_ games: [SoccerPayloadGame], slug: String, name: String) -> Data {
        let events = games.map { game in
            #"{"id":"\#(game.id)","date":"2026-12-15T19:00:00Z","name":"Away at Home","shortName":"AWY @ HOM","status":{"type":{"state":"\#(game.state)","shortDetail":"\#(game.detail)","detail":"\#(game.detail)"}},"competitions":[{"competitors":[{"id":"\#(game.awayID)","homeAway":"away","score":"\#(game.awayScore)","team":{"id":"\#(game.awayID)","displayName":"Away Team"}},{"id":"\#(game.homeID)","homeAway":"home","score":"\#(game.homeScore)","team":{"id":"\#(game.homeID)","displayName":"Home Team"}}]}]}"#
        }.joined(separator: ",")
        return Data(#"{"leagues":[{"slug":"\#(slug)","name":"\#(name)","abbreviation":"\#(name)"}],"events":[\#(events)]}"#.utf8)
    }

    private func slugHeaderPayload(_ games: [SoccerPayloadGame], slug: String, name: String) -> Data {
        let events = games.map { game in
            #"{"id":"\#(game.id)","date":"2026-12-15T19:00:00Z","name":"Away at Home","shortName":"AWY @ HOM","fullStatus":{"type":{"state":"\#(game.state)","shortDetail":"\#(game.detail)","detail":"\#(game.detail)"}},"competitors":[{"id":"\#(game.awayID)","homeAway":"away","score":"\#(game.awayScore)","displayName":"Away Team"},{"id":"\#(game.homeID)","homeAway":"home","score":"\#(game.homeScore)","displayName":"Home Team"}]}"#
        }.joined(separator: ",")
        return Data(#"{"sports":[{"slug":"soccer","leagues":[{"slug":"\#(slug)","name":"\#(name)","abbreviation":"\#(name)","events":[\#(events)]}]}]}"#.utf8)
    }

    private func cachedSlugGame(_ id: String, slug: String, name: String, awayID: String, homeID: String, awayScore: String, homeScore: String) -> Game {
        let league = League(id: "soccer/\(slug)", sport: .soccer, slug: slug, name: name, abbreviation: name)
        func competitor(_ teamID: String, _ score: String, isHome: Bool) -> Competitor {
            Competitor(
                key: TeamKey(leagueID: league.id, teamID: teamID),
                displayName: isHome ? "Home Team" : "Away Team",
                shortName: isHome ? "HOM" : "AWY", abbreviation: isHome ? "HOM" : "AWY",
                location: nil, colorHex: nil, alternateColorHex: nil,
                logoURL: nil, logoDarkURL: nil, score: score, isHome: isHome)
        }
        return Game(
            id: id, league: league,
            startDate: ISO8601DateFormatter().date(from: "2026-12-15T19:00:00Z")!,
            name: "Away at Home", shortName: "AWY @ HOM",
            status: GameStatus(state: .live, shortDetail: "39'", detail: "39'"),
            away: competitor(awayID, awayScore, isHome: false),
            home: competitor(homeID, homeScore, isHome: true),
            broadcasts: [])
    }

    /// #16 bounded fallback representative (under DEFAULT eligibility, no injection):
    /// a newly enabled slug (`esp.1`) whose ID is missing from an empty decodable site
    /// 200 runs exactly one bounded original header poll query for that slug and
    /// recovers the target by team ID. The catalog-level assertion for every enabled
    /// slug's fallback is in ScheduleRequestPlanningTests' route tables.
    @Test func newlyEnabledEsp1MissingIDRecoversViaOneBoundedFallback() async {
        let plan = ScheduleRequestPlanner.plan(
            targets: [ScheduleRequestPlanner.Target(eventID: "401900001", sport: .soccer, leagueSlug: "esp.1", scheduledStart: ISO8601DateFormatter().date(from: "2026-12-15T19:00:00Z")!)],
            calendar: calendar)
        #expect(plan.requests.count == 1, "esp.1 default-eligible (#16)")
        let cached = cachedSlugGame("401900001", slug: "esp.1", name: "LaLiga", awayID: "11", homeID: "22", awayScore: "0", homeScore: "0")
        let recovered = SoccerPayloadGame(id: "401900001", awayID: "11", homeID: "22", awayScore: "1", homeScore: "0", detail: "68'")
        let loader = ScriptedScheduleLoader([
            ("site/v2/sports/soccer/esp.1/scoreboard", [.ok(slugSitePayload([], slug: "esp.1", name: "LaLiga"))]),
            ("league=esp.1", [.ok(slugHeaderPayload([recovered], slug: "esp.1", name: "LaLiga"))]),
        ])
        let result = await fetchTargeted(loader: loader, clock: ScheduleTestClock(autoAdvance: true), plan: plan, cached: [cached])
        #expect(await requestedURLs(loader) == [
            "https://site.api.espn.com/apis/site/v2/sports/soccer/esp.1/scoreboard?dates=20261215&limit=500",
            "https://site.web.api.espn.com/apis/v2/scoreboard/header?sport=soccer&league=esp.1&dates=20261116-20261119&limit=500",
        ])
        let merge = ScheduleMerge.mergingPollWithCoverage(cached: [cached], polled: result.games)
        #expect(merge.coveredIDs == ["401900001"])
        #expect(merge.games.first { $0.id == "401900001" }?.away.score == "1")
        #expect(merge.games.first { $0.id == "401900001" }?.status.detail == "68'")
    }

    /// #16 excluded-slug execution seam: under default eligibility a `gua.1` target
    /// (pilot-sampled, no Swift sweep — unproven) plans no site request, so the targeted
    /// fetch runs exactly its original header poll query, no `/sports/` URL.
    @Test func excludedGua1TargetedFetchUsesHeaderPollOnly() async {
        let plan = ScheduleRequestPlanner.plan(
            targets: [ScheduleRequestPlanner.Target(eventID: "7043", sport: .soccer, leagueSlug: "gua.1", scheduledStart: ISO8601DateFormatter().date(from: "2026-12-15T19:00:00Z")!)],
            calendar: calendar)
        #expect(plan.requests.isEmpty)
        let loader = ScriptedScheduleLoader([("league=gua.1", [.ok(slugHeaderPayload([
            SoccerPayloadGame(id: "7043", awayID: "11", homeID: "22", awayScore: "1", homeScore: "0", detail: "41'")
        ], slug: "gua.1", name: "Liga Nacional"))])])
        let result = await fetchTargeted(loader: loader, clock: ScheduleTestClock(autoAdvance: true), plan: plan, cached: [cachedSlugGame("7043", slug: "gua.1", name: "Liga Nacional", awayID: "11", homeID: "22", awayScore: "1", homeScore: "0")])
        let urls = await requestedURLs(loader)
        #expect(urls.count == 1)
        #expect(urls.first?.contains("/sports/") == false)
        #expect(urls.first?.contains("league=gua.1") == true)
        #expect(result.games.map(\.id) == ["7043"])
    }

    // MARK: #12 same-URL in-flight sharing

    /// Bounded spin (suite precedent) so a stuck consumer fails fast instead of hanging.
    private func spinUntil(_ condition: @Sendable () async -> Bool) async -> Bool {
        var spins = 0
        while spins < 20_000 {
            if await condition() { return true }
            await Task.yield()
            spins += 1
        }
        return false
    }

    /// Gives a just-started consumer every chance to reach the transport before asserting
    /// the shared-request count (a non-sharing consumer would record its own request here).
    private func settleConsumer() async {
        for _ in 0..<5_000 { await Task.yield() }
    }

    /// #12 point 5: two concurrent fetches needing the identical URL (hero poll + discovery
    /// on the real store) are served by exactly ONE HTTP request; both consumers decode the
    /// shared body independently.
    @Test func concurrentSameURLFetchesShareOneHTTPRequest() async throws {
        let loader = ScriptedScheduleLoader([("league=nba", [.ok(try loadFixture("header-nba"))])])
        await loader.hold(matching: "league=nba")
        let client = ESPNScheduleClient(loader: loader)
        let calendar = calendar
        let query = LeagueQuery(sport: .basketball, leagueSlug: "nba")
        let first = Task { await client.fetch([query], now: Date(), calendar: calendar) }
        #expect(await spinUntil { await loader.totalAttempts == 1 })
        let second = Task { await client.fetch([query], now: Date(), calendar: calendar) }
        await settleConsumer()
        #expect(await loader.totalAttempts == 1)  // The second consumer joined the in-flight request.
        await loader.releaseHeld()
        let firstResult = await first.value
        let secondResult = await second.value
        #expect(await loader.totalAttempts == 1)
        #expect(!firstResult.games.isEmpty)
        #expect(secondResult.games.map { $0.id } == firstResult.games.map { $0.id })
        #expect(firstResult.failedQueries.isEmpty && secondResult.failedQueries.isEmpty)
    }

    /// #12 point 5: cancelling one consumer of a shared request discards only that
    /// consumer's result; the shared HTTP call completes for the survivor, so the count
    /// stays at exactly one attempt.
    @Test func cancellingOneSharedConsumerDoesNotCorruptTheOther() async throws {
        let loader = ScriptedScheduleLoader([("league=nba", [.ok(try loadFixture("header-nba"))])])
        await loader.hold(matching: "league=nba")
        let client = ESPNScheduleClient(loader: loader)
        let calendar = calendar
        let query = LeagueQuery(sport: .basketball, leagueSlug: "nba")
        let survivor = Task { await client.fetch([query], now: Date(), calendar: calendar) }
        #expect(await spinUntil { await loader.totalAttempts == 1 })
        let victim = Task { await client.fetch([query], now: Date(), calendar: calendar) }
        await settleConsumer()
        #expect(await loader.totalAttempts == 1)
        victim.cancel()
        await loader.releaseHeld()
        let survivorResult = await survivor.value
        let victimResult = await victim.value
        #expect(await loader.totalAttempts == 1)
        #expect(!survivorResult.games.isEmpty)
        #expect(victimResult.games.isEmpty)  // Cancelled load discards the shared body.
        #expect(victimResult.failedQueries == [query])
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
