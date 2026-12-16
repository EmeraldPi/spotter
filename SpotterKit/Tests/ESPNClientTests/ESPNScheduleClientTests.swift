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
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
