import ESPNClient
import Foundation
import SpotterFeed
import SpotterModels
import Storage
import Testing
@testable import Spotter

/// Cancellable one-shot change signal over the store's observable log/report/revision reads.
/// Waits made through it (and the loader's) throw `CancellationError` promptly when the waiting
/// task is cancelled, removing the waiter first; the suite `.timeLimit` is the backstop.
@MainActor
private final class StoreChangeSignal {
    private var waiters: [UUID: CheckedContinuation<Void, Never>] = [:]

    func arm(_ store: ScheduleStore) {
        withObservationTracking {
            _ = store.diagnosticLogEntries
            _ = store.lastFetchReport
            _ = store.gamesRevision
        } onChange: { [weak self] in
            MainActor.assumeIsolated { self?.fire() }
        }
    }

    func wait() async throws {
        try Task.checkCancellation()
        let id = UUID()
        await withTaskCancellationHandler {
            await withCheckedContinuation { waiters[id] = $0 }
        } onCancel: {
            Task { @MainActor in self.cancelWaiter(id) }
        }
    }

    private func cancelWaiter(_ id: UUID) {
        waiters.removeValue(forKey: id)?.resume()
    }

    private func fire() {
        let waiting = Array(waiters.values)
        waiters = [:]
        for continuation in waiting { continuation.resume() }
    }
}

/// Live Score Freshness #03 baseline characterization (revision 2497bd2): real `ScheduleStore`,
/// `ESPNScheduleClient`, feed builder, manual clock and gated loader over synthetic payloads.
/// Correct-behavior expectations that fail on the current code use `withKnownIssue` so the
/// deviation is recorded, not enshrined — D2/D3 were flipped to real assertions by #05; D1 remains.
/// Controlled time only; no network, no wall-clock timings, no render-time claims. Waits are
/// cancellable loader/diagnostic signals; held loader requests are released by deferred cleanup
/// on failure or cancellation as well as on the happy path.
@Suite(.timeLimit(.minutes(1)))
@MainActor
struct ScheduleBaselineTests {
    private typealias Baseline = ScheduleBaseline

    private func removeCache(_ file: URL) {
        try? FileManager.default.removeItem(at: file.deletingLastPathComponent())
    }

    /// Deferred cleanup: unblocks any held loader requests so a failed/cancelled test cannot
    /// strand the poll/refresh tasks it started. Idempotent on the happy path.
    private func releaseHeldRequests(_ loader: GatedScheduleLoader) {
        Task {
            await loader.stopHolding()
            await loader.releaseHeld()
        }
    }

    private func identity(_ file: URL) -> Baseline.SnapshotIdentity {
        Baseline.snapshotIdentity(at: file)
    }

    private func savedGames(_ file: URL) async throws -> [Game] {
        try #require(try await JSONFileStore<ScheduleSnapshot>(fileURL: file).load()).games
    }

    /// Bounded, cancellable wait until `predicate` holds. Arms observation before reading the
    /// predicate (all on the main actor, so no change can slip between), then suspends.
    private func waitUntil(store: ScheduleStore, _ predicate: () -> Bool) async throws {
        while true {
            let signal = StoreChangeSignal()
            signal.arm(store)
            if predicate() { return }
            try await signal.wait()
        }
    }

    private func queryFinishedCount(store: ScheduleStore, query: LeagueQuery) -> Int {
        store.diagnosticLogEntries.filter {
            if case .queryFinished(let diagnostic) = $0.event { return diagnostic.query == query }
            return false
        }.count
    }

    /// The soccer queryFinished diagnostic is appended only after that query's `onQueryResult`
    /// delivery, so reaching `count` proves the incremental publication already happened —
    /// without depending on the publication (`gamesRevision`) behavior under test.
    private func waitForQueryFinished(store: ScheduleStore, query: LeagueQuery, count: Int) async throws {
        try await waitUntil(store: store) { queryFinishedCount(store: store, query: query) >= count }
    }

    /// Store seeded by a real full `start()` fetch: soccer live39 (+NBA when requested), revision 1.
    private func seededStore(kickoff: Date, includeNBA: Bool = false) async throws -> (ScheduleStore, GatedScheduleLoader, ManualPlaybackClock, URL) {
        let loader = Baseline.baselineLoader()
        await Baseline.installCollegeFootballRoute(on: loader)
        await loader.setRoute(matching: Baseline.soccerDiscovery, steps: [.ok(Baseline.soccerPayload(kickoff: kickoff, bradford: Baseline.bradford(), second: Baseline.secondSoccer()))])
        if includeNBA {
            // Discovery stays the header query; the seed date is Eastern-safe so later NBA
            // polls plan exactly one site request at any wall-clock time (#09).
            await loader.setRoute(matching: Baseline.nbaLeague, steps: [.ok(Baseline.nbaPayload(kickoff: Baseline.easternSafeKickoff(), game: Baseline.nba()))])
        }
        let (cache, file) = Baseline.emptyCache()
        let clock = ManualPlaybackClock()
        // #10: this suite characterizes store/poll-loop semantics on the original soccer
        // header poll path, so `eng.1` eligibility is removed (every other league keeps
        // production routing, e.g. NBA site legs). `eng.1` site routing is pinned by the
        // #10 reconciliation tests.
        let store = Baseline.makeStore(loader: loader, cache: cache, clock: clock, eligibleLeagues: Baseline.soccerHeaderEligibility)
        await store.start()
        #expect(store.gamesRevision == 1)
        #expect(Baseline.scoreLine(store.game(id: Baseline.bradfordID)) == "39' 0–2 live")
        return (store, loader, clock, file)
    }

    private func finalSoccerPayload(kickoff: Date) -> Data {
        Baseline.soccerPayload(
            kickoff: kickoff,
            bradford: Baseline.bradford(state: "post", minute: "FT", awayScore: "5"),
            second: Baseline.secondSoccer(minute: "40'"))
    }

    // MARK: Harness probe (B1)

    @Test func cancelledLoaderWaitThrowsPromptlyAndLoaderStaysUsable() async throws {
        let loader = Baseline.baselineLoader()
        // Absent event: if this wait ignored cancellation the suite time limit would fail it.
        let waiting = Task { try await loader.waitForCompleted(matching: "baseline-absent-", count: 1) }
        waiting.cancel()
        await #expect(throws: CancellationError.self) { try await waiting.value }
        // Waiter cleanup: the loader still answers and satisfies a fresh wait immediately.
        _ = try await loader.data(for: URLRequest(url: URL(string: "https://example.invalid/baseline")!))
        try await loader.waitForCompleted(matching: "baseline", count: 1)
    }

    // MARK: Launch

    @Test func cachedLaunchShowsBradfordBeforeFullFetchPublishes() async throws {
        let kickoff = Baseline.alignedKickoff()
        let cached = try Baseline.decodedGames(Baseline.soccerPayload(kickoff: kickoff, bradford: Baseline.bradford(), second: Baseline.secondSoccer()))
        let (cache, file) = try await Baseline.seededCache(games: cached, fetchedAt: Date())
        defer { removeCache(file) }
        let loader = Baseline.baselineLoader()
        defer { releaseHeldRequests(loader) }
        await Baseline.installCollegeFootballRoute(on: loader)
        await loader.setRoute(matching: Baseline.soccerDiscovery, steps: [.ok(finalSoccerPayload(kickoff: kickoff))])
        await loader.hold(matching: Baseline.hockeyDiscovery)
        let clock = ManualPlaybackClock()
        let store = Baseline.makeStore(loader: loader, cache: cache, clock: clock)

        let start = Task { await store.start() }
        try await loader.waitForStarted(matching: Baseline.soccerDiscovery, count: 1)
        try await loader.waitForStarted(matching: Baseline.hockeyDiscovery, count: 1)
        #expect(store.hasLoaded)
        #expect(store.games == cached)
        #expect(store.gamesRevision == 1)
        #expect(Baseline.scoreLine(store.game(id: Baseline.bradfordID)) == "39' 0–2 live")
        #expect(Baseline.feed(store: store, now: Date()).featured.map(\.id).contains(Baseline.bradfordID))

        await loader.stopHolding()
        await loader.releaseHeld()
        await start.value
        #expect(Baseline.scoreLine(store.game(id: Baseline.bradfordID)) == "FT 0–5 final")
        #expect(store.gamesRevision == 2)
    }

    @Test func emptyLaunchHasNoGamesUntilFirstFullFetchPublishes() async throws {
        let kickoff = Baseline.alignedKickoff()
        let (cache, file) = Baseline.emptyCache()
        defer { removeCache(file) }
        let loader = Baseline.baselineLoader()
        defer { releaseHeldRequests(loader) }
        await Baseline.installCollegeFootballRoute(on: loader)
        await loader.setRoute(matching: Baseline.soccerDiscovery, steps: [.ok(Baseline.soccerPayload(kickoff: kickoff, bradford: Baseline.bradford(), second: Baseline.secondSoccer()))])
        await loader.hold(matching: Baseline.hockeyDiscovery)
        let clock = ManualPlaybackClock()
        let store = Baseline.makeStore(loader: loader, cache: cache, clock: clock)

        let start = Task { await store.start() }
        try await loader.waitForStarted(matching: Baseline.soccerDiscovery, count: 1)
        try await loader.waitForStarted(matching: Baseline.hockeyDiscovery, count: 1)
        #expect(store.hasLoaded)
        #expect(store.games.isEmpty)
        #expect(store.gamesRevision == 0)

        await loader.stopHolding()
        await loader.releaseHeld()
        await start.value
        #expect(store.games.map(\.id) == [Baseline.bradfordID, Baseline.secondID])
        #expect(store.gamesRevision == 1)
    }

    // MARK: Foreground 299s / 300s

    private func agedStore(ageSeconds: TimeInterval) async throws -> (ScheduleStore, GatedScheduleLoader, ManualPlaybackClock, URL, Date) {
        let setupStart = Date()  // Slack guard below: the 299s case has <1s of real-clock slack.
        let kickoff = Baseline.alignedKickoff()
        let cached = try Baseline.decodedGames(Baseline.soccerPayload(kickoff: kickoff, bradford: Baseline.bradford(), second: Baseline.secondSoccer()))
        let (cache, file) = try await Baseline.seededCache(games: cached, fetchedAt: Date().addingTimeInterval(-ageSeconds))
        let loader = Baseline.baselineLoader()
        await loader.setRoute(matching: "espn.com", steps: [.ok(Data(), status: 404)])
        let clock = ManualPlaybackClock()
        let store = Baseline.makeStore(loader: loader, cache: cache, clock: clock, eligibleLeagues: Baseline.soccerHeaderEligibility)
        await store.start()  // Cache publishes; the failed full fetch leaves `lastFullFetch` aged.
        #expect(Date().timeIntervalSince(setupStart) < 1, "299s slack guard: aged setup consumed the 1s boundary slack")
        #expect(store.hasLoaded)
        #expect(store.gamesRevision == 1)
        #expect(Baseline.scoreLine(store.game(id: Baseline.bradfordID)) == "39' 0–2 live")
        #expect(store.lastFetchReport?.kind == .full)
        return (store, loader, clock, file, kickoff)
    }

    private func installSuccessRoutes(loader: GatedScheduleLoader, kickoff: Date) async {
        await loader.setRoute(matching: "espn.com", steps: [.ok(Baseline.emptyHeader)])
        await Baseline.installCollegeFootballRoute(on: loader)
        await loader.setRoute(matching: Baseline.soccerDiscovery, steps: [.ok(finalSoccerPayload(kickoff: kickoff))])
        await loader.setRoute(matching: Baseline.soccerLeague, steps: [.ok(Baseline.soccerPayload(kickoff: kickoff, bradford: Baseline.bradford(), second: Baseline.secondSoccer()))])
    }

    @Test func foregroundAt299SecondsPollsOnlyAndDoesNotRunFullRefresh() async throws {
        let (store, loader, clock, file, kickoff) = try await agedStore(ageSeconds: 299)
        defer { removeCache(file) }
        await installSuccessRoutes(loader: loader, kickoff: kickoff)
        let startedBefore = await loader.startedURLs.count
        let identityBefore = identity(file)

        await store.handleScenePhase(.active)
        #expect(await loader.startedURLs.count == startedBefore)
        #expect(Baseline.scoreLine(store.game(id: Baseline.bradfordID)) == "39' 0–2 live")

        let owner = UUID()
        store.setLiveContentVisible(true, owner: owner)
        defer { store.setLiveContentVisible(false, owner: owner) }
        #expect(await loader.startedCount(matching: Baseline.soccerLeague) == 0)  // Covering attempt owns the deadline.
        await clock.advance(by: 30)
        try await loader.waitForCompleted(matching: Baseline.soccerLeague, count: 1)
        let soccerQuery = LeagueCatalog.pollQuery(for: store.game(id: Baseline.bradfordID)!.league)
        try await waitForQueryFinished(store: store, query: soccerQuery, count: 1)
        try await waitUntil(store: store) { store.lastFetchReport?.kind == .poll }
        #expect(store.gamesRevision == 1)  // Unchanged live payload: accepted, but no publication.
        #expect(store.consecutiveLiveMisses(for: Baseline.bradfordID) == 0)
        #expect(identity(file) == identityBefore)  // Unchanged poll: no snapshot save.
    }

    @Test func foregroundAt300SecondsRunsFullRefresh() async throws {
        let (store, loader, clock, file, kickoff) = try await agedStore(ageSeconds: 300)
        _ = clock
        defer { removeCache(file) }
        await installSuccessRoutes(loader: loader, kickoff: kickoff)
        let startedBefore = await loader.startedURLs.count
        let identityBefore = identity(file)

        await store.handleScenePhase(.active)
        #expect(await loader.startedURLs.count - startedBefore == 13)  // 11 default queries, 13 URLs.
        #expect(store.lastFetchReport?.kind == .full)
        #expect(store.lastFetchReport?.queries.count == LeagueCatalog.defaultQueries.count)
        #expect(Baseline.scoreLine(store.game(id: Baseline.bradfordID)) == "FT 0–5 final")
        #expect(store.gamesRevision == 2)
        #expect(identity(file) != identityBefore)  // Full refresh saved once (atomic replacement).
        #expect(try await savedGames(file) == store.games)
    }

    // MARK: Full refresh ordering (deviation D1) and stale discovery (D2, flipped by #05)

    @Test func manualFullRefreshWaitsForHeldUnrelatedSportBeforePublishingFinal() async throws {
        let kickoff = Baseline.alignedKickoff()
        let (store, loader, _, file) = try await seededStore(kickoff: kickoff)
        defer { removeCache(file) }
        defer { releaseHeldRequests(loader) }
        await loader.setRoute(matching: Baseline.soccerDiscovery, steps: [.ok(finalSoccerPayload(kickoff: kickoff))])
        await loader.hold(matching: Baseline.hockeyDiscovery)
        let revisionBefore = store.gamesRevision
        let hockeyCompletedBefore = await loader.completedCount(matching: Baseline.hockeyDiscovery)
        let identityBefore = identity(file)

        let refresh = Task { await store.refresh() }
        try await loader.waitForStarted(matching: Baseline.hockeyDiscovery, count: hockeyCompletedBefore + 1)
        try await loader.waitForCompleted(matching: Baseline.soccerDiscovery, count: 2)  // Seed start + this refresh.
        #expect(await loader.completedCount(matching: Baseline.hockeyDiscovery) == hockeyCompletedBefore)
        #expect(store.isRefreshing)
        #expect(identity(file) == identityBefore)  // Nothing published or saved while held.
        withKnownIssue("D1: full refresh publishes atomically, so the targeted final waits for a held unrelated sport") {
            #expect(Baseline.scoreLine(store.game(id: Baseline.bradfordID)) == "FT 0–5 final")
            #expect(store.gamesRevision == revisionBefore + 1)
        }

        await loader.stopHolding()
        await loader.releaseHeld()
        await refresh.value
        #expect(Baseline.scoreLine(store.game(id: Baseline.bradfordID)) == "FT 0–5 final")
        #expect(Baseline.scoreLine(store.game(id: Baseline.secondID)) == "40' 1–1 live")
        #expect(store.lastFetchReport?.kind == .full)
        #expect(identity(file) != identityBefore)  // Exactly the completed full refresh saved.
        #expect(try await savedGames(file) == store.games)
    }

    @Test func staleDiscoveryAfterFreshFinalPollRegressesScore() async throws {
        let kickoff = Baseline.alignedKickoff()
        let (store, loader, _, file) = try await seededStore(kickoff: kickoff)
        defer { removeCache(file) }
        await loader.setRoute(matching: Baseline.soccerLeague, steps: [.ok(finalSoccerPayload(kickoff: kickoff))])
        await store.refreshLive()
        #expect(Baseline.scoreLine(store.game(id: Baseline.bradfordID)) == "FT 0–5 final")
        #expect(!Baseline.feed(store: store, now: Date()).featured.map(\.id).contains(Baseline.bradfordID))

        await loader.setRoute(matching: Baseline.soccerDiscovery, steps: [.ok(Baseline.soccerPayload(kickoff: kickoff, bradford: Baseline.bradford(), second: Baseline.secondSoccer()))])
        await store.refresh()
        // #05 D2 flip: the confirmed final survives the stale discovery below.
        #expect(Baseline.scoreLine(store.game(id: Baseline.bradfordID)) == "FT 0–5 final")
        #expect(!Baseline.feed(store: store, now: Date()).featured.map(\.id).contains(Baseline.bradfordID))
        #expect(await loader.completedCount(matching: Baseline.soccerDiscovery) == 2)
    }

    @Test func fullRefreshOmissionOfBradfordIsBaselineDeviation() async throws {
        let kickoff = Baseline.alignedKickoff()
        let (store, loader, _, file) = try await seededStore(kickoff: kickoff)
        defer { removeCache(file) }
        // Bradford covered by an accepted league poll first (verified, miss 0)…
        await loader.setRoute(matching: Baseline.soccerLeague, steps: [.ok(Baseline.soccerPayload(kickoff: kickoff, bradford: Baseline.bradford(), second: Baseline.secondSoccer()))])
        await store.refreshLive()
        #expect(store.consecutiveLiveMisses(for: Baseline.bradfordID) == 0)
        let identityBefore = identity(file)

        // …then a successful soccer discovery that omits Bradford entirely.
        await loader.setRoute(matching: Baseline.soccerDiscovery, steps: [.ok(Baseline.soccerPayload(kickoff: kickoff, events: [Baseline.secondSoccer()]))])
        await store.refresh()
        // #05 D3 flip: the covered active game is retained through the successful omission.
        #expect(store.game(id: Baseline.bradfordID) != nil)
        #expect(Baseline.scoreLine(store.game(id: Baseline.bradfordID)) == "39' 0–2 live")
        #expect(store.consecutiveLiveMisses(for: Baseline.bradfordID) == 0)  // Full refreshes never count misses.
        #expect(store.lastFetchReport?.kind == .full)
        #expect(identity(file) != identityBefore)  // The full refresh still saved its slate.
        #expect(try await savedGames(file) == store.games)  // Save contents track the store either way.
    }

    // MARK: Live poll publication, misses, resets

    @Test func livePollPublishesFinalWhileUnrelatedNBAQueryHeld() async throws {
        let kickoff = Baseline.alignedKickoff()
        let (store, loader, _, file) = try await seededStore(kickoff: kickoff, includeNBA: true)
        defer { removeCache(file) }
        defer { releaseHeldRequests(loader) }
        let finalPayload = finalSoccerPayload(kickoff: kickoff)
        // #09: the NBA poll leg is the single-date site request (1 request, site bytes);
        // the header query remains only as the bounded fallback, unused when covered.
        let nbaUnchanged = Baseline.nbaSitePayload(kickoff: kickoff, game: Baseline.nba())
        await loader.setRoute(matching: Baseline.soccerLeague, steps: [.ok(finalPayload)])
        await loader.setRoute(matching: Baseline.nbaSiteLeague, steps: [.ok(nbaUnchanged)])
        await loader.hold(matching: Baseline.nbaSiteLeague)
        let bytesBefore = await loader.responseBytes
        let identityBefore = identity(file)
        let soccerQuery = LeagueCatalog.pollQuery(for: store.game(id: Baseline.bradfordID)!.league)

        let poll = Task { await store.refreshLive() }
        // queryFinished is delivered after onQueryResult, so this proves the soccer publication
        // without depending on it — and fails cleanly (not hangs) if incremental delivery breaks.
        try await waitForQueryFinished(store: store, query: soccerQuery, count: 1)
        #expect(store.gamesRevision == 2)  // Asserted BEFORE the held NBA query is released.
        #expect(Baseline.scoreLine(store.game(id: Baseline.bradfordID)) == "FT 0–5 final")
        #expect(Baseline.scoreLine(store.game(id: Baseline.nbaID)) == "Q2 38–40 live")
        #expect(await loader.completedCount(matching: Baseline.nbaLeague) == 1)  // Only the seed discovery (header); the held site leg has not completed.
        #expect(identity(file) == identityBefore)  // No save mid-poll: saves happen once at poll end.
        let feed = Baseline.feed(store: store, now: Date())
        #expect(!feed.featured.map(\.id).contains(Baseline.bradfordID))
        #expect(feed.featured.map(\.id).contains(Baseline.secondID))

        await loader.stopHolding()
        await loader.releaseHeld()
        await poll.value
        #expect(await loader.responseBytes - bytesBefore == finalPayload.count + nbaUnchanged.count)
        let completed = await loader.completedURLs
        let soccerLast = completed.lastIndex(where: { $0.contains(Baseline.soccerLeague) })
        let nbaLast = completed.lastIndex(where: { $0.contains(Baseline.nbaSiteLeague) })
        #expect(soccerLast != nil && nbaLast != nil && soccerLast! < nbaLast!)
        #expect(store.lastFetchReport?.kind == .poll)
        #expect(identity(file) != identityBefore)  // The completed poll saved once at its end.
        #expect(try await savedGames(file) == store.games)
        #expect(try await savedGames(file).first { $0.id == Baseline.bradfordID }?.away.score == "5")
    }

    @Test func pollOmissionCountsMissUnchangedLiveResetsAndClockOnlyPublishes() async throws {
        let kickoff = Baseline.alignedKickoff()
        let (store, loader, _, file) = try await seededStore(kickoff: kickoff)
        defer { removeCache(file) }
        let omit = Baseline.soccerPayload(kickoff: kickoff, events: [Baseline.secondSoccer()])
        let unchanged = Baseline.soccerPayload(kickoff: kickoff, bradford: Baseline.bradford(), second: Baseline.secondSoccer())
        let clock40 = Baseline.soccerPayload(kickoff: kickoff, bradford: Baseline.bradford(minute: "40'"), second: Baseline.secondSoccer(minute: "40'"))
        await loader.setRoute(matching: Baseline.soccerLeague, steps: [.ok(omit), .ok(unchanged), .ok(omit), .ok(clock40)])
        let soccerQuery = LeagueCatalog.pollQuery(for: store.game(id: Baseline.bradfordID)!.league)
        let identityBefore = identity(file)

        await store.refreshLive()  // Completed poll, Bradford omitted: one miss, score kept, no revision, no save.
        #expect(store.consecutiveLiveMisses(for: Baseline.bradfordID) == 1)
        #expect(store.gamesRevision == 1)
        #expect(identity(file) == identityBefore)
        #expect(Baseline.scoreLine(store.game(id: Baseline.bradfordID)) == "39' 0–2 live")
        #expect(Baseline.feed(store: store, now: Date()).featured.map(\.id).contains(Baseline.bradfordID))
        let omitRow = store.lastFetchReport?.queries.first { $0.query == soccerQuery }
        #expect(omitRow?.matchedTargetCount == 1 && omitRow?.missingTargetCount == 1 && omitRow?.failedTargetCount == 0)

        await store.refreshLive()  // Unchanged live present: reset without a revision bump or a save.
        #expect(store.consecutiveLiveMisses(for: Baseline.bradfordID) == 0)
        #expect(store.gamesRevision == 1)
        #expect(identity(file) == identityBefore)

        await store.refreshLive()  // Omitted again.
        #expect(store.consecutiveLiveMisses(for: Baseline.bradfordID) == 1)

        await store.refreshLive()  // Clock-only change: publishes once, resets, saves once.
        #expect(store.consecutiveLiveMisses(for: Baseline.bradfordID) == 0)
        #expect(store.gamesRevision == 2)
        #expect(identity(file) != identityBefore)
        #expect(Baseline.scoreLine(store.game(id: Baseline.bradfordID)) == "40' 0–2 live")
        let clockRow = store.lastFetchReport?.queries.first { $0.query == soccerQuery }
        #expect(clockRow?.matchedTargetCount == 2 && clockRow?.missingTargetCount == 0)
        #expect(try await savedGames(file) == store.games)

        // Contrast: a full refresh saves even when its publication is a no-op.
        let identityBeforeFull = identity(file)
        await loader.setRoute(matching: Baseline.soccerDiscovery, steps: [.ok(clock40)])
        await store.refresh()
        #expect(store.gamesRevision == 2)
        #expect(store.lastFetchReport?.kind == .full)
        #expect(identity(file) != identityBeforeFull)
        #expect(try await savedGames(file) == store.games)
    }

    @Test func cancelledPollNeitherCountsMissNorResets() async throws {
        let kickoff = Baseline.alignedKickoff()
        let (store, loader, _, file) = try await seededStore(kickoff: kickoff)
        defer { removeCache(file) }
        defer { releaseHeldRequests(loader) }
        let omit = Baseline.soccerPayload(kickoff: kickoff, events: [Baseline.secondSoccer()])
        let unchanged = Baseline.soccerPayload(kickoff: kickoff, bradford: Baseline.bradford(), second: Baseline.secondSoccer())
        await loader.setRoute(matching: Baseline.soccerLeague, steps: [.ok(omit), .ok(unchanged)])
        await store.refreshLive()
        #expect(store.consecutiveLiveMisses(for: Baseline.bradfordID) == 1)
        let identityBefore = identity(file)

        // Discarded unchanged-present result: no reset.
        await loader.hold(matching: Baseline.soccerLeague)
        let poll = Task { await store.refreshLive() }
        try await loader.waitForStarted(matching: Baseline.soccerLeague, count: 2)
        poll.cancel()
        await loader.stopHolding()
        await loader.releaseHeld()
        await poll.value
        #expect(store.lastDiscardedPollReason == .cancelled)
        #expect(store.consecutiveLiveMisses(for: Baseline.bradfordID) == 1)
        #expect(store.gamesRevision == 1)
        #expect(identity(file) == identityBefore)  // Discarded poll saves nothing.
        #expect(Baseline.scoreLine(store.game(id: Baseline.bradfordID)) == "39' 0–2 live")

        // Discarded omitted result: no miss increment either.
        await loader.setRoute(matching: Baseline.soccerLeague, steps: [.ok(omit)])
        await loader.hold(matching: Baseline.soccerLeague)
        let cancelledOmission = Task { await store.refreshLive() }
        try await loader.waitForStarted(matching: Baseline.soccerLeague, count: 3)
        cancelledOmission.cancel()
        await loader.stopHolding()
        await loader.releaseHeld()
        await cancelledOmission.value
        #expect(store.lastDiscardedPollReason == .cancelled)
        #expect(store.consecutiveLiveMisses(for: Baseline.bradfordID) == 1)
        #expect(identity(file) == identityBefore)
    }

    @Test func supersededPollNeitherCountsMissNorResets() async throws {
        let kickoff = Baseline.alignedKickoff()
        let (store, loader, _, file) = try await seededStore(kickoff: kickoff, includeNBA: true)
        defer { removeCache(file) }
        defer { releaseHeldRequests(loader) }
        let omit = Baseline.soccerPayload(kickoff: kickoff, events: [Baseline.secondSoccer()])
        let unchanged = Baseline.soccerPayload(kickoff: kickoff, bradford: Baseline.bradford(), second: Baseline.secondSoccer())
        await loader.setRoute(matching: Baseline.soccerLeague, steps: [.ok(omit), .ok(omit), .ok(unchanged)])
        // #09: NBA poll legs are single-date site requests (seed discovery stays header).
        await loader.setRoute(matching: Baseline.nbaSiteLeague, steps: [.ok(Baseline.nbaSitePayload(kickoff: kickoff, game: Baseline.nba()))])
        await store.refreshLive()
        await store.refreshLive()
        #expect(store.consecutiveLiveMisses(for: Baseline.bradfordID) == 2)
        let identityBeforeFull = identity(file)

        await loader.hold(matching: Baseline.soccerLeague)
        let poll = Task { await store.refreshLive() }
        try await loader.waitForStarted(matching: Baseline.soccerLeague, count: 3)
        try await loader.waitForCompleted(matching: Baseline.nbaSiteLeague, count: 3)  // Polls 1–2 + held poll's NBA site leg (seed was header discovery).

        // A full refresh that cannot cover soccer (discovery 404s, and its personalized fallback
        // URL matches the same 404 substring) but changes the NBA game: it bumps the full
        // generation without touching Bradford's coverage, so any reset afterwards could only
        // come from the discarded poll.
        let nbaChanged = Baseline.nbaPayload(kickoff: kickoff, game: Baseline.nba(detail: "Q3", awayScore: "55", homeScore: "51"))
        await loader.setRoute(matching: Baseline.soccerDiscovery, steps: [.ok(Data(), status: 404)])
        await loader.setRoute(matching: Baseline.nbaLeague, steps: [.ok(nbaChanged)])
        await store.refresh()
        #expect(Baseline.scoreLine(store.game(id: Baseline.nbaID)) == "Q3 51–55 live")
        let identityAfterFull = identity(file)
        #expect(identityAfterFull != identityBeforeFull)  // The full refresh saved.

        await loader.stopHolding()
        await loader.releaseHeld()
        await poll.value
        #expect(store.lastDiscardedPollReason == .supersededByFullRefresh)
        #expect(store.consecutiveLiveMisses(for: Baseline.bradfordID) == 2)
        #expect(identity(file) == identityAfterFull)  // The discarded poll saved nothing.
        #expect(Baseline.scoreLine(store.game(id: Baseline.bradfordID)) == "39' 0–2 live")
    }

    @Test func supersededOmissionPollDoesNotCountMiss() async throws {
        let kickoff = Baseline.alignedKickoff()
        let (store, loader, _, file) = try await seededStore(kickoff: kickoff, includeNBA: true)
        defer { removeCache(file) }
        defer { releaseHeldRequests(loader) }
        let omit = Baseline.soccerPayload(kickoff: kickoff, events: [Baseline.secondSoccer()])
        await loader.setRoute(matching: Baseline.soccerLeague, steps: [.ok(omit), .ok(omit)])
        // #09: NBA poll legs are single-date site requests (seed discovery stays header).
        await loader.setRoute(matching: Baseline.nbaSiteLeague, steps: [.ok(Baseline.nbaSitePayload(kickoff: kickoff, game: Baseline.nba()))])
        await store.refreshLive()
        #expect(store.consecutiveLiveMisses(for: Baseline.bradfordID) == 1)

        await loader.hold(matching: Baseline.soccerLeague)
        let poll = Task { await store.refreshLive() }
        try await loader.waitForStarted(matching: Baseline.soccerLeague, count: 2)
        try await loader.waitForCompleted(matching: Baseline.nbaSiteLeague, count: 2)  // Poll1 + held poll's NBA site leg (seed was header discovery).

        let nbaChanged = Baseline.nbaPayload(kickoff: kickoff, game: Baseline.nba(detail: "Q3", awayScore: "55", homeScore: "51"))
        await loader.setRoute(matching: Baseline.soccerDiscovery, steps: [.ok(Data(), status: 404)])
        await loader.setRoute(matching: Baseline.nbaLeague, steps: [.ok(nbaChanged)])
        await store.refresh()
        #expect(Baseline.scoreLine(store.game(id: Baseline.nbaID)) == "Q3 51–55 live")
        let identityAfterFull = identity(file)

        await loader.stopHolding()
        await loader.releaseHeld()
        await poll.value
        #expect(store.lastDiscardedPollReason == .supersededByFullRefresh)
        #expect(store.consecutiveLiveMisses(for: Baseline.bradfordID) == 1)  // Discarded omission counts no miss.
        #expect(identity(file) == identityAfterFull)
        #expect(Baseline.scoreLine(store.game(id: Baseline.bradfordID)) == "39' 0–2 live")
    }

    // MARK: Uninterrupted lease polling

    @Test func uninterruptedLeasePollingPublishesClockThenFinalAndStopsWithoutDemand() async throws {
        let kickoff = Baseline.alignedKickoff()
        let (store, loader, clock, file) = try await seededStore(kickoff: kickoff)
        defer { removeCache(file) }
        let clock40 = Baseline.soccerPayload(kickoff: kickoff, bradford: Baseline.bradford(minute: "40'"), second: Baseline.secondSoccer(minute: "40'"))
        let finalBoth = Baseline.soccerPayload(
            kickoff: kickoff,
            bradford: Baseline.bradford(state: "post", minute: "FT", awayScore: "5"),
            second: Baseline.secondSoccer(minute: "41'"))
        await loader.setRoute(matching: Baseline.soccerLeague, steps: [.ok(clock40), .ok(finalBoth)])
        let soccerQuery = LeagueCatalog.pollQuery(for: store.game(id: Baseline.bradfordID)!.league)
        let owner = UUID()
        store.setLiveContentVisible(true, owner: owner)
        defer { store.setLiveContentVisible(false, owner: owner) }
        #expect(await loader.startedCount(matching: Baseline.soccerLeague) == 0)  // Covering full attempt owns the deadline.

        await clock.advance(by: 30)
        try await loader.waitForCompleted(matching: Baseline.soccerLeague, count: 1)
        try await waitForQueryFinished(store: store, query: soccerQuery, count: 1)
        #expect(Baseline.scoreLine(store.game(id: Baseline.bradfordID)) == "40' 0–2 live")
        #expect(store.gamesRevision == 2)
        #expect(ScheduleStore.needsPolling(in: Baseline.feed(store: store, now: Date()).pollingGames, now: Date()))

        await clock.advance(by: 30)
        try await loader.waitForCompleted(matching: Baseline.soccerLeague, count: 2)
        try await waitForQueryFinished(store: store, query: soccerQuery, count: 2)
        #expect(Baseline.scoreLine(store.game(id: Baseline.bradfordID)) == "FT 0–5 final")
        #expect(store.gamesRevision == 3)

        await clock.advance(by: 30)  // Bradford final leaves demand; second game still polls unchanged.
        try await loader.waitForCompleted(matching: Baseline.soccerLeague, count: 3)
        try await waitForQueryFinished(store: store, query: soccerQuery, count: 3)
        #expect(await loader.startedCount(matching: Baseline.soccerLeague) == 3)
        #expect(store.gamesRevision == 3)

        store.setLiveContentVisible(false, owner: owner)
        await clock.advance(by: 120)
        #expect(await loader.startedCount(matching: Baseline.soccerLeague) == 3)
    }
}
