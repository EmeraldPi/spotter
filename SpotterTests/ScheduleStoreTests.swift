import ESPNClient
import Foundation
import SpotterModels
import SpotterFeed
import SpotterNetworking
import Storage
import Testing
@testable import Spotter

/// Suspends every request until `open()`.
private actor SuspendingLoader: HTTPDataLoading {
    private let gate = Gate()
    var entered: Int { get async { await gate.entered } }
    func open() async { await gate.open() }

    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        await gate.pass()
        throw URLError(.notConnectedToInternet)
    }
    func bytes(for request: URLRequest) async throws -> (HTTPByteStream, HTTPURLResponse) {
        await gate.pass()
        throw URLError(.notConnectedToInternet)
    }
}

/// Scripted ESPN answers for the traced-update scenario: NBA steps are consumed per request (the last repeats),
/// the soccer league's request can be held until released. Payloads are mutated recorded fixtures, never network.
private actor TraceLoader: HTTPDataLoading {
    enum NBAStep: Sendable { case payload(Data); case status(Int) }

    private var nbaSteps: [NBAStep]
    private var soccerPayload: Data
    private var soccerHeld: Bool
    private var held: [CheckedContinuation<Void, Never>] = []
    private(set) var enteredNBA = 0
    private(set) var enteredSoccer = 0
    private(set) var responseBytes = 0

    init(nbaSteps: [NBAStep], soccerPayload: Data, soccerHeld: Bool = false) {
        self.nbaSteps = nbaSteps
        self.soccerPayload = soccerPayload
        self.soccerHeld = soccerHeld
    }

    func releaseSoccer() {
        soccerHeld = false
        let waiting = held
        held = []
        for continuation in waiting { continuation.resume() }
    }

    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let url = request.url!.absoluteString
        if url.contains("league=nba") {
            enteredNBA += 1
            let step = nbaSteps.count > 1 ? nbaSteps.removeFirst() : (nbaSteps.first ?? .status(500))
            switch step {
            case .payload(let data):
                responseBytes += data.count
                return (data, HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
            case .status(let code):
                return (Data(), HTTPURLResponse(url: request.url!, statusCode: code, httpVersion: nil, headerFields: nil)!)
            }
        }
        enteredSoccer += 1
        if soccerHeld { await withCheckedContinuation { held.append($0) } }
        responseBytes += soccerPayload.count
        return (soccerPayload, HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
    }

    func bytes(for request: URLRequest) async throws -> (HTTPByteStream, HTTPURLResponse) {
        throw URLError(.unsupportedURL)
    }
}

/// Mutates one event of a recorded header fixture: its date, raw status/scores and detail, or empties every league.
private func mutatedHeaderFixture(
    _ name: String, eventID: String, date: Date, state: String? = nil,
    awayScore: String? = nil, homeScore: String? = nil, shortDetail: String? = nil, empty: Bool = false
) throws -> Data {
    let raw = try Data(contentsOf: Bundle.main.url(forResource: name, withExtension: "json")!)
    let parsedObject = try JSONSerialization.jsonObject(with: raw)
    var root = try #require(parsedObject as? [String: Any])
    let formatter = ISO8601DateFormatter()
    var sports = (root["sports"] as? [[String: Any]]) ?? []
    for sportIndex in sports.indices {
        var sport = sports[sportIndex]
        guard let leagues = sport["leagues"] as? [[String: Any]] else { continue }
        var newLeagues = leagues
        for leagueIndex in newLeagues.indices {
            var league = newLeagues[leagueIndex]
            var events = (league["events"] as? [[String: Any]]) ?? []
            if empty { events = [] }
            for eventIndex in events.indices where events[eventIndex]["id"] as? String == eventID {
                var event = events[eventIndex]
                event["date"] = formatter.string(from: date)
                if let state {
                    event["status"] = state
                    var fullStatus = (event["fullStatus"] as? [String: Any]) ?? [:]
                    var type = (fullStatus["type"] as? [String: Any]) ?? [:]
                    type["state"] = state
                    type["completed"] = state == "post"
                    if let shortDetail { type["shortDetail"] = shortDetail; type["detail"] = shortDetail }
                    fullStatus["type"] = type
                    event["fullStatus"] = fullStatus
                }
                if awayScore != nil || homeScore != nil {
                    var competitors = (event["competitors"] as? [[String: Any]]) ?? []
                    for competitorIndex in competitors.indices {
                        let side = competitors[competitorIndex]["homeAway"] as? String
                        if side == "away", let awayScore { competitors[competitorIndex]["score"] = awayScore }
                        if side == "home", let homeScore { competitors[competitorIndex]["score"] = homeScore }
                    }
                    event["competitors"] = competitors
                }
                events[eventIndex] = event
            }
            league["events"] = events
            newLeagues[leagueIndex] = league
        }
        sport["leagues"] = newLeagues
        sports[sportIndex] = sport
    }
    root["sports"] = sports
    return try JSONSerialization.data(withJSONObject: root)
}

/// Seeded live game for the traced-update scenarios. Team IDs default to placeholders for games
/// whose ids never appear in a poll payload (trace-b, second-nba — omission targets only); the
/// NBA event 401910007 must carry the real header-nba fixture ids (Memphis "29" away,
/// Cleveland "5" home) or the team-ID merge correctly rejects its poll updates as uncovered.
private func traceGame(
    id: String, league: League, awayScore: String, homeScore: String, start: Date,
    awayTeamID: String = "away", homeTeamID: String = "home"
) -> Game {
    func competitor(_ team: String, home: Bool, score: String) -> Competitor {
        Competitor(
            key: TeamKey(leagueID: league.id, teamID: team), displayName: team, shortName: team,
            abbreviation: team, location: nil, colorHex: nil, alternateColorHex: nil, logoURL: nil,
            logoDarkURL: nil, score: score, isHome: home)
    }
    return Game(
        id: id, league: league, startDate: start, name: "\(id) name", shortName: id,
        status: GameStatus(state: .live, shortDetail: "Q1", detail: "1st Quarter"),
        away: competitor(awayTeamID, home: false, score: awayScore),
        home: competitor(homeTeamID, home: true, score: homeScore), broadcasts: [])
}

@MainActor
struct ScheduleStoreTests {
    @Test func hasLoadedAfterCacheReadBeforeNetworkRefreshFinishes() async throws {
        let file = URL.temporaryDirectory.appending(path: "SpotterTests-\(UUID().uuidString)/schedule.json")
        let cache = JSONFileStore<ScheduleSnapshot>(fileURL: file)
        try await cache.save(ScheduleSnapshot(fetchedAt: .now, games: Array(PreviewData.games.prefix(2))))
        let loader = SuspendingLoader()
        let store = ScheduleStore(client: ESPNScheduleClient(loader: loader), cache: cache)
        #expect(!store.hasLoaded)

        let start = Task { await store.start() }
        while await loader.entered == 0 { await Task.yield() }
        #expect(store.hasLoaded)
        #expect(store.games.count == 2)
        await loader.open()
        await start.value
    }

    @Test func gamesRevisionAdvancesForAcceptedCacheFullAndLiveUpdates() async throws {
        // Preview seed.
        let h = ScheduleLeaseHarness()
        #expect(h.store.gamesRevision == 1)
        #expect(ScheduleStore(previewGames: []).gamesRevision == 0)

        // Full refresh with different data.
        await h.store.refresh()
        #expect(h.store.gamesRevision == 2)

        // Live poll with a score/clock change.
        let owner = UUID()
        let live = ScheduleLeaseHarness()
        let seeded = live.store.gamesRevision
        live.store.setLiveContentVisible(true, owner: owner)
        await live.clock.advance(by: 30)
        await settle(400)
        #expect(live.store.gamesRevision == seeded + 1)
        live.store.setLiveContentVisible(false, owner: owner)

        // Cache load.
        let file = URL.temporaryDirectory.appending(path: "SpotterTests-\(UUID().uuidString)/schedule.json")
        let cache = JSONFileStore<ScheduleSnapshot>(fileURL: file)
        try await cache.save(ScheduleSnapshot(fetchedAt: .now, games: Array(PreviewData.games.prefix(2))))
        let loader = SuspendingLoader()
        let store = ScheduleStore(client: ESPNScheduleClient(loader: loader), cache: cache)
        let start = Task { await store.start() }
        while await loader.entered == 0 { await Task.yield() }
        #expect(store.gamesRevision == 1)
        await loader.open()
        await start.value
    }

    @Test func gamesRevisionIgnoresNoOpFailedAndCancelledUpdates() async throws {
        // Identical data: a second full refresh of the same payload changes nothing.
        let h = ScheduleLeaseHarness()
        await h.store.refresh()
        let afterFirst = h.store.gamesRevision
        await h.store.refresh()
        #expect(h.store.gamesRevision == afterFirst)

        // Failed refresh (offline loader) keeps the cached games and the revision.
        let file = URL.temporaryDirectory.appending(path: "SpotterTests-\(UUID().uuidString)/schedule.json")
        let cache = JSONFileStore<ScheduleSnapshot>(fileURL: file)
        try await cache.save(ScheduleSnapshot(fetchedAt: .now, games: Array(PreviewData.games.prefix(2))))
        let loader = SuspendingLoader()
        let store = ScheduleStore(client: ESPNScheduleClient(loader: loader), cache: cache)
        await loader.open()
        await store.start()
        #expect(store.gamesRevision == 1)
        #expect(store.refreshProblem != nil)

        // A cancelled live tick (last owner leaves mid-fetch) publishes nothing.
        let owner = UUID()
        let c = ScheduleLeaseHarness()
        c.store.setLiveContentVisible(true, owner: owner)
        await c.loader.hold()
        await c.clock.advance(by: 30)
        await settle(400)
        let before = c.store.gamesRevision
        c.store.setLiveContentVisible(false, owner: owner)
        await c.loader.stopHolding()
        await c.loader.releaseHeld()
        await settle(400)
        #expect(c.store.gamesRevision == before)

        // A stale tick superseded by a newer full refresh publishes nothing either.
        let s = ScheduleLeaseHarness()
        s.store.setLiveContentVisible(true, owner: owner)
        await s.loader.hold()
        await s.clock.advance(by: 30)
        await settle(400)
        await s.loader.setPayload(ScheduleLeaseHarness.fixture("header-soccer-discovery"))
        await s.loader.stopHolding()
        await s.store.refresh()
        let afterRefresh = s.store.gamesRevision
        await s.loader.releaseHeld()
        await settle(400)
        #expect(s.store.gamesRevision == afterRefresh)
        s.store.setLiveContentVisible(false, owner: owner)
    }

    @Test func cancelledFullRefreshPublishesNothingAndKeepsRevision() async {
        let h = ScheduleLeaseHarness()
        let games = h.store.games
        let revision = h.store.gamesRevision
        await h.loader.hold()
        let task = Task { await h.store.refresh() }
        while await h.loader.entered == 0 { await Task.yield() }
        task.cancel()
        await h.loader.stopHolding()
        await h.loader.releaseHeld()
        await task.value
        #expect(h.store.games == games)
        #expect(h.store.gamesRevision == revision)
        #expect(h.store.isRefreshing == false)
    }

    /// T4 trace, step 1: live A (NBA) returns 2–0 while live B's league (soccer) is still held. A's new score
    /// must be visible in the store while the slower query has not completed.
    @Test(arguments: ["in", "post"])
    func livePollPublishesCompletedQueryWhileSlowerQueryIsHeld(state: String) async throws {
        let start = Date().addingTimeInterval(-3600)
        let nba = League(id: "basketball/nba", sport: .basketball, slug: "nba", name: "NBA", abbreviation: "NBA")
        let epl = League(id: "soccer/eng.1", sport: .soccer, slug: "eng.1", name: "EPL", abbreviation: "EPL")
        let a = traceGame(id: "401910007", league: nba, awayScore: "1", homeScore: "0", start: start, awayTeamID: "29", homeTeamID: "5")
        let b = traceGame(id: "trace-b", league: epl, awayScore: "0", homeScore: "0", start: start)
        let secondNBA = traceGame(id: "second-nba", league: nba, awayScore: "0", homeScore: "0", start: start)
        let updated = try mutatedHeaderFixture(
            "header-nba", eventID: a.id, date: start, state: state, awayScore: "2", homeScore: "0", shortDetail: "Q2")
        let emptySoccer = try mutatedHeaderFixture("header-soccer-discovery", eventID: "unused", date: start, empty: true)
        let loader = TraceLoader(nbaSteps: [.payload(updated)], soccerPayload: emptySoccer, soccerHeld: true)
        // Trace intent is incremental publication, not routing (#09: NBA site rollout is
        // pinned in the planning/reconciliation suites), so eligibility is emptied and the
        // header poll path under trace runs byte-for-byte as before.
        let store = ScheduleStore(
            previewGames: [a, secondNBA, b], client: ESPNScheduleClient(loader: loader),
            siteScoreboardEligibleLeagues: [])

        let poll = Task { await store.refreshLive() }
        // Query completion follows the incremental callback, irrespective of task scheduling.
        while store.diagnosticLogEntries.isEmpty { await Task.yield() }
        #expect(store.game(id: a.id)?.status.state == (state == "in" ? .live : .final))
        #expect(store.game(id: a.id)?.away.score == "2")
        #expect(store.game(id: b.id)?.away.score == "0")
        await loader.releaseSoccer()
        await poll.value
        #expect(store.game(id: a.id)?.away.score == "2")
        #expect(await loader.enteredNBA == 1)
        #expect(await loader.enteredSoccer == 1)
        #expect(await loader.responseBytes == updated.count + emptySoccer.count)
        print("Fixture \(state): \(updated.count + emptySoccer.count) bytes, 2 requests")
    }

    /// T1+T5 full trace: A updates, is then omitted by a successful poll, its query fails, it is omitted again
    /// (three completed misses → stale presentation, score kept, persisted status untouched), then returns final.
    @Test func tracedUpdateThroughMissStaleAndFinal() async throws {
        let start = Date().addingTimeInterval(-3600)
        let nba = League(id: "basketball/nba", sport: .basketball, slug: "nba", name: "NBA", abbreviation: "NBA")
        let epl = League(id: "soccer/eng.1", sport: .soccer, slug: "eng.1", name: "EPL", abbreviation: "EPL")
        let a = traceGame(id: "401910007", league: nba, awayScore: "1", homeScore: "0", start: start, awayTeamID: "29", homeTeamID: "5")
        let b = traceGame(id: "trace-b", league: epl, awayScore: "0", homeScore: "0", start: start)
        let live2 = try mutatedHeaderFixture(
            "header-nba", eventID: a.id, date: start, state: "in", awayScore: "2", homeScore: "0", shortDetail: "Q2")
        let emptyNBA = try mutatedHeaderFixture("header-nba", eventID: a.id, date: start, empty: true)
        let final = try mutatedHeaderFixture(
            "header-nba", eventID: a.id, date: start, state: "post", awayScore: "2", homeScore: "0", shortDetail: "Final")
        let emptySoccer = try mutatedHeaderFixture("header-soccer-discovery", eventID: "unused", date: start, empty: true)
        let loader = TraceLoader(
            nbaSteps: [.payload(live2), .payload(emptyNBA), .status(404), .payload(emptyNBA), .payload(final)],
            soccerPayload: emptySoccer)
        // Header poll path is the subject of this trace (#09 seam; see above).
        let store = ScheduleStore(
            previewGames: [a, b], client: ESPNScheduleClient(loader: loader),
            siteScoreboardEligibleLeagues: [])
        store.setVerboseRequestLogging(true)
        let nbaQuery = LeagueCatalog.pollQuery(for: nba)

        // Poll 1: A matched at 2–0.
        await store.refreshLive()
        #expect(store.game(id: a.id)?.away.score == "2")
        #expect(store.consecutiveLiveMisses(for: a.id) == 0)
        #expect(!store.staleLiveGameIDs.contains(a.id))
        let report1 = try #require(store.lastFetchReport)
        #expect(report1.kind == .poll)
        #expect(report1.startedAt != nil)
        #expect(report1.publishedAt != nil)
        let row1 = try #require(report1.queries.first { $0.query == nbaQuery })
        #expect(row1.matchedTargetCount == 1 && row1.missingTargetCount == 0 && row1.failedTargetCount == 0)

        // Poll 2: A's league succeeds but omits A — miss 1, last score kept, still live-presented.
        await store.refreshLive()
        #expect(store.game(id: a.id)?.away.score == "2")
        #expect(store.game(id: a.id)?.status.state == .live)
        #expect(store.consecutiveLiveMisses(for: a.id) == 1)
        #expect(!store.staleLiveGameIDs.contains(a.id))
        let row2 = try #require(store.lastFetchReport?.queries.first { $0.query == nbaQuery })
        #expect(row2.matchedTargetCount == 0 && row2.missingTargetCount == 1 && row2.failedTargetCount == 0)
        #expect(store.diagnosticLogEntries.contains {
            if case .queryFinished(let q) = $0.event { return q.query == nbaQuery && q.missingTargetCount == 1 }
            return false
        })

        // Poll 3: A's query fails — miss 2. Poll 4: omitted again — miss 3, treatment goes stale.
        await store.refreshLive()
        #expect(store.consecutiveLiveMisses(for: a.id) == 2)
        let row3 = try #require(store.lastFetchReport?.queries.first { $0.query == nbaQuery })
        #expect(row3.failedTargetCount == 1 && row3.missingTargetCount == 0)
        await store.refreshLive()
        #expect(store.consecutiveLiveMisses(for: a.id) == 3)
        #expect(store.staleLiveGameIDs.contains(a.id))
        #expect(store.game(id: a.id)?.status.state == .live)  // persisted interpretation untouched
        #expect(store.game(id: a.id)?.away.score == "2")

        // Feed: stale A keeps its row card and score but loses live Featured priority; B (still verified
        // only by omission — also missing) — assert on A specifically.
        let feed = HomeFeedBuilder.build(
            games: store.games, day: .today, filter: FeedFilter(), preferences: Preferences(),
            now: Date(), calendar: .current, staleLiveGameIDs: store.staleLiveGameIDs)
        #expect(!feed.featured.map(\.id).contains(a.id))
        #expect(feed.rows.flatMap(\.games).first { $0.id == a.id }?.away.score == "2")

        // Poll 5: A returns final — stale treatment clears immediately.
        await store.refreshLive()
        #expect(store.game(id: a.id)?.status.state == .final)
        #expect(store.consecutiveLiveMisses(for: a.id) == 0)
        #expect(!store.staleLiveGameIDs.contains(a.id))
    }

    /// T5: an accepted live result resets misses even at 0–0 and even when the score did not change.
    @Test func acceptedUnchangedAndZeroZeroResultsResetMisses() async throws {
        let start = Date().addingTimeInterval(-3600)
        let nba = League(id: "basketball/nba", sport: .basketball, slug: "nba", name: "NBA", abbreviation: "NBA")
        let a = traceGame(id: "401910007", league: nba, awayScore: "0", homeScore: "0", start: start, awayTeamID: "29", homeTeamID: "5")
        let zeroZero = try mutatedHeaderFixture(
            "header-nba", eventID: a.id, date: start, state: "in", awayScore: "0", homeScore: "0", shortDetail: "Q1")
        let emptyNBA = try mutatedHeaderFixture("header-nba", eventID: a.id, date: start, empty: true)
        let loader = TraceLoader(nbaSteps: [.payload(emptyNBA), .payload(zeroZero)], soccerPayload: emptyNBA)
        // Header poll path is the subject here (#09 seam; see livePollPublishes… above).
        let store = ScheduleStore(
            previewGames: [a], client: ESPNScheduleClient(loader: loader),
            siteScoreboardEligibleLeagues: [])

        await store.refreshLive()  // omitted: miss 1
        #expect(store.consecutiveLiveMisses(for: a.id) == 1)
        await store.refreshLive()  // accepted 0–0 live row: reset
        #expect(store.consecutiveLiveMisses(for: a.id) == 0)
        #expect(store.game(id: a.id)?.status.state == .live)
    }

    /// T5 feedback loop: under Live-only a stale game leaves the presentation feed, so lease demand must
    /// be derived stale-agnostic (as GamesView does) or the recovery poll never runs.
    @Test func liveOnlyFilterKeepsPollingDemandWhileOnlyStaleGameRemains() async throws {
        let start = Date().addingTimeInterval(-3600)
        let nba = League(id: "basketball/nba", sport: .basketball, slug: "nba", name: "NBA", abbreviation: "NBA")
        let a = traceGame(id: "401910007", league: nba, awayScore: "2", homeScore: "0", start: start, awayTeamID: "29", homeTeamID: "5")
        let emptyNBA = try mutatedHeaderFixture("header-nba", eventID: a.id, date: start, empty: true)
        let recovered = try mutatedHeaderFixture(
            "header-nba", eventID: a.id, date: start, state: "in", awayScore: "3", homeScore: "0", shortDetail: "Q3")
        let loader = TraceLoader(
            nbaSteps: [.payload(emptyNBA), .payload(emptyNBA), .payload(emptyNBA), .payload(recovered)],
            soccerPayload: emptyNBA)
        let clock = ManualPlaybackClock()
        // Header poll path is the subject here (#09 seam; see livePollPublishes… above).
        let store = ScheduleStore(
            previewGames: [a], client: ESPNScheduleClient(loader: loader),
            sleep: { try await clock.sleep($0) }, elapsed: { clock.now },
            siteScoreboardEligibleLeagues: [])
        let lease = ScreenLiveLease(owner: UUID()) { store.setLiveContentVisible($0, owner: $1) }
        // Exercise the actual presentation feed, including its recovery demand.
        func demand() -> Bool {
            let now = Date()
            let feed = HomeFeedBuilder.build(
                games: store.games, day: .today, filter: FeedFilter(liveOnly: true), preferences: Preferences(),
                now: now, calendar: .current, staleLiveGameIDs: store.staleLiveGameIDs)
            return ScheduleStore.needsPolling(in: feed.pollingGames, now: now)
        }
        lease.update(needsPolling: demand(), isPresented: true, isForeground: true)
        for _ in 0..<2 {
            await clock.waitForSleep()
            await clock.advance(by: 30)
        }
        await clock.waitForSleep()  // polls at 0, 30, 60 s: three completed misses
        #expect(store.staleLiveGameIDs.contains(a.id))
        lease.update(needsPolling: demand(), isPresented: true, isForeground: true)
        #expect(demand())
        guard demand() else { return }
        await clock.advance(by: 30)
        await clock.waitForSleep()
        #expect(store.game(id: a.id)?.away.score == "3")  // the recovery poll still ran
        #expect(!store.staleLiveGameIDs.contains(a.id))
        lease.update(needsPolling: false, isPresented: false, isForeground: true)
    }
}
