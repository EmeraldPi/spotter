import ESPNClient
import Foundation
import SpotterFeed
import SpotterModels
import SpotterNetworking
import Storage
import Testing
@testable import Spotter

/// Selective two-gate loader: discovery (`sport=soccer&dates=`) and the soccer league poll
/// (`league=eng.1`) can be held and released independently, so overlapping full/poll completion
/// orders are deterministic without sleeps. Everything else answers the empty header body.
private actor TwoGateLoader: HTTPDataLoading {
    private var discoveryData: Data
    private var leagueData: Data
    private(set) var startedURLs: [String] = []
    private var discoveryOpen = true
    private var leagueOpen = true
    private var heldDiscovery: [CheckedContinuation<Void, Never>] = []
    private var heldLeague: [CheckedContinuation<Void, Never>] = []
    private var waiters: [UUID: CheckedContinuation<Void, Never>] = [:]

    init(discovery: Data, league: Data) {
        self.discoveryData = discovery
        self.leagueData = league
    }

    func setDiscovery(_ data: Data) { discoveryData = data }
    func setLeague(_ data: Data) { leagueData = data }
    func holdDiscovery() { discoveryOpen = false }
    func holdLeague() { leagueOpen = false }

    func openDiscovery() {
        discoveryOpen = true
        let waiting = heldDiscovery
        heldDiscovery = []
        for continuation in waiting { continuation.resume() }
    }

    func openLeague() {
        leagueOpen = true
        let waiting = heldLeague
        heldLeague = []
        for continuation in waiting { continuation.resume() }
    }

    func waitForStarted(matching substring: String, count: Int) async throws {
        while startedURLs.filter({ $0.contains(substring) }).count < count {
            try Task.checkCancellation()
            let id = UUID()
            await withTaskCancellationHandler {
                await withCheckedContinuation { waiters[id] = $0 }
            } onCancel: {
                Task { await self.cancelWaiter(id) }
            }
        }
    }

    private func cancelWaiter(_ id: UUID) {
        waiters.removeValue(forKey: id)?.resume()
    }

    private func wakeWaiters() {
        let waiting = Array(waiters.values)
        waiters = [:]
        for continuation in waiting { continuation.resume() }
    }

    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let address = request.url!.absoluteString
        startedURLs.append(address)
        wakeWaiters()
        let body: Data
        if address.contains("sport=soccer&dates=") {
            if !discoveryOpen { await withCheckedContinuation { heldDiscovery.append($0) } }
            body = discoveryData
        } else if address.contains("league=eng.1") {
            if !leagueOpen { await withCheckedContinuation { heldLeague.append($0) } }
            body = leagueData
        } else if address.contains("/sports/football/college-football/scoreboard") {
            body = Data(#"{"events":[],"leagues":[{"slug":"college-football"}]}"#.utf8)
        } else {
            body = Data(#"{"sports":[]}"#.utf8)
        }
        return (body, HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
    }

    func bytes(for request: URLRequest) async throws -> (HTTPByteStream, HTTPURLResponse) {
        throw URLError(.unsupportedURL)
    }
}

/// Live Score Freshness #05: a fast targeted update survives atomic full discovery — late,
/// stale or omitting — in both completion orders, while later-started discovery still corrects
/// it and uncovered polls count misses by acceptance, not presence. Real store + real client +
/// real merge over the #03 baseline spec; deterministic gate continuations only, no sleeps.
@Suite(.timeLimit(.minutes(1)))
@MainActor
struct ScheduleReconciliationTests {
    private typealias Baseline = ScheduleBaseline

    private func removeCache(_ file: URL) {
        try? FileManager.default.removeItem(at: file.deletingLastPathComponent())
    }

    private func releaseGates(_ loader: TwoGateLoader) {
        Task {
            await loader.openDiscovery()
            await loader.openLeague()
        }
    }

    private func gateStore(kickoff: Date, seed: Data? = nil, seedScoreLine: String = "39' 0–2 live") async throws -> (ScheduleStore, TwoGateLoader, URL) {
        let seed = seed ?? Baseline.soccerPayload(
            kickoff: kickoff, bradford: Baseline.bradford(), second: Baseline.secondSoccer())
        let loader = TwoGateLoader(discovery: seed, league: seed)
        let (cache, file) = Baseline.emptyCache()
        let clock = ManualPlaybackClock()
        let store = ScheduleStore(
            client: ESPNScheduleClient(loader: loader, sleep: { _ in }),
            cache: cache, sleep: { try await clock.sleep($0) }, elapsed: { clock.now })
        await store.start()
        #expect(store.gamesRevision == 1)
        #expect(Baseline.scoreLine(store.game(id: Baseline.bradfordID)) == seedScoreLine)
        return (store, loader, file)
    }

    private func seededBaselineStore(kickoff: Date) async throws -> (ScheduleStore, GatedScheduleLoader, URL) {
        let loader = Baseline.baselineLoader()
        await Baseline.installCollegeFootballRoute(on: loader)
        await loader.setRoute(matching: Baseline.soccerDiscovery, steps: [.ok(Baseline.soccerPayload(kickoff: kickoff, bradford: Baseline.bradford(), second: Baseline.secondSoccer()))])
        let (cache, file) = Baseline.emptyCache()
        let clock = ManualPlaybackClock()
        let store = Baseline.makeStore(loader: loader, cache: cache, clock: clock)
        await store.start()
        #expect(store.gamesRevision == 1)
        #expect(Baseline.scoreLine(store.game(id: Baseline.bradfordID)) == "39' 0–2 live")
        return (store, loader, file)
    }

    private func savedGames(_ file: URL) async throws -> [Game] {
        try #require(try await JSONFileStore<ScheduleSnapshot>(fileURL: file).load()).games
    }

    /// Poll completes first (discovery started earlier, held): accepted 68′ survives the late
    /// stale discovery, the discovery generation is fenced out of diagnostics, and the unrelated
    /// second-game update in that same discovery still applies.
    @Test func accepted68SurvivesLateStaleDiscoveryAndUnrelatedUpdateApplies() async throws {
        let kickoff = Baseline.alignedKickoff()
        let (store, loader, file) = try await gateStore(kickoff: kickoff)
        defer { removeCache(file) }
        defer { releaseGates(loader) }
        // The poll payload carries only Bradford: the second game stays uncovered by targeted
        // acceptance, so its discovery update below is an unrelated change that must apply.
        await loader.setLeague(Baseline.soccerPayload(
            kickoff: kickoff, events: [Baseline.bradford(minute: "68'", awayScore: "3")]))
        await loader.setDiscovery(Baseline.soccerPayload(
            kickoff: kickoff,
            bradford: Baseline.bradford(minute: "66'"),
            second: Baseline.secondSoccer(minute: "41'", awayScore: "2")))
        await loader.holdDiscovery()

        let full = Task { await store.refresh() }
        try await loader.waitForStarted(matching: Baseline.soccerDiscovery, count: 2)
        let poll = Task { await store.refreshLive() }
        await poll.value
        #expect(Baseline.scoreLine(store.game(id: Baseline.bradfordID)) == "68' 0–3 live")
        #expect(store.gamesRevision == 2)
        #expect(Baseline.scoreLine(store.game(id: Baseline.secondID)) == "39' 1–1 live")
        #expect(store.consecutiveLiveMisses(for: Baseline.secondID) == 1)  // Omitted by the poll.

        await loader.openDiscovery()
        await full.value
        // No transient rollback: Bradford never left 68′, revision advanced once for the second game.
        #expect(Baseline.scoreLine(store.game(id: Baseline.bradfordID)) == "68' 0–3 live")
        #expect(Baseline.scoreLine(store.game(id: Baseline.secondID)) == "41' 1–2 live")
        #expect(store.consecutiveLiveMisses(for: Baseline.secondID) == 0)  // Fresh discovery verifies it.
        #expect(store.gamesRevision == 3)
        // The poll started after the discovery, so the discovery's diagnostics generation is stale.
        #expect(store.lastFetchReport?.kind == .poll)
        #expect(try await savedGames(file) == store.games)
    }

    /// Discovery completes first (both started, poll held): the stale copy publishes, then the
    /// later-started poll's correct final still applies over it.
    @Test func staleDiscoveryFirstThenCorrectFinalFromLaterPoll() async throws {
        let kickoff = Baseline.alignedKickoff()
        let (store, loader, file) = try await gateStore(kickoff: kickoff)
        defer { removeCache(file) }
        defer { releaseGates(loader) }
        await loader.setDiscovery(Baseline.soccerPayload(
            kickoff: kickoff,
            bradford: Baseline.bradford(minute: "40'"),
            second: Baseline.secondSoccer()))
        await loader.setLeague(Baseline.soccerPayload(
            kickoff: kickoff,
            bradford: Baseline.bradford(state: "post", minute: "FT", awayScore: "5"),
            second: Baseline.secondSoccer(minute: "40'")))
        await loader.holdDiscovery()
        await loader.holdLeague()

        let full = Task { await store.refresh() }
        try await loader.waitForStarted(matching: Baseline.soccerDiscovery, count: 2)
        let poll = Task { await store.refreshLive() }
        try await loader.waitForStarted(matching: Baseline.soccerLeague, count: 1)

        await loader.openDiscovery()
        await full.value
        #expect(Baseline.scoreLine(store.game(id: Baseline.bradfordID)) == "40' 0–2 live")
        #expect(store.gamesRevision == 2)

        await loader.openLeague()
        await poll.value
        #expect(Baseline.scoreLine(store.game(id: Baseline.bradfordID)) == "FT 0–5 final")
        #expect(Baseline.scoreLine(store.game(id: Baseline.secondID)) == "40' 1–1 live")
        #expect(store.gamesRevision == 3)
        #expect(!Baseline.feed(store: store, now: Date()).featured.map(\.id).contains(Baseline.bradfordID))
        #expect(try await savedGames(file) == store.games)
    }

    /// A discovery that starts after the targeted acceptance is the correction path: the reduced
    /// score applies wholesale (no highest-score/clock rule involved).
    @Test func laterStartedDiscoveryAppliesReducedScoreCorrection() async throws {
        let kickoff = Baseline.alignedKickoff()
        let (store, loader, file) = try await seededBaselineStore(kickoff: kickoff)
        defer { removeCache(file) }
        await loader.setRoute(matching: Baseline.soccerLeague, steps: [.ok(Baseline.soccerPayload(
            kickoff: kickoff,
            bradford: Baseline.bradford(minute: "68'", awayScore: "3"),
            second: Baseline.secondSoccer()))])
        await store.refreshLive()
        #expect(Baseline.scoreLine(store.game(id: Baseline.bradfordID)) == "68' 0–3 live")
        #expect(store.gamesRevision == 2)

        await loader.setRoute(matching: Baseline.soccerDiscovery, steps: [.ok(Baseline.soccerPayload(
            kickoff: kickoff,
            bradford: Baseline.bradford(minute: "69'"),
            second: Baseline.secondSoccer()))])
        await store.refresh()
        #expect(Baseline.scoreLine(store.game(id: Baseline.bradfordID)) == "69' 0–2 live")
        #expect(store.gamesRevision == 3)
        #expect(try await savedGames(file) == store.games)
    }

    /// A new valid final from discovery progresses over an accepted live update.
    @Test func discoveryFinalProgressesOverAcceptedLive() async throws {
        let kickoff = Baseline.alignedKickoff()
        let (store, loader, file) = try await seededBaselineStore(kickoff: kickoff)
        defer { removeCache(file) }
        await loader.setRoute(matching: Baseline.soccerLeague, steps: [.ok(Baseline.soccerPayload(
            kickoff: kickoff,
            bradford: Baseline.bradford(minute: "68'", awayScore: "3"),
            second: Baseline.secondSoccer()))])
        await store.refreshLive()
        #expect(Baseline.scoreLine(store.game(id: Baseline.bradfordID)) == "68' 0–3 live")

        await loader.setRoute(matching: Baseline.soccerDiscovery, steps: [.ok(Baseline.soccerPayload(
            kickoff: kickoff,
            bradford: Baseline.bradford(state: "post", minute: "FT", awayScore: "3"),
            second: Baseline.secondSoccer()))])
        await store.refresh()
        #expect(Baseline.scoreLine(store.game(id: Baseline.bradfordID)) == "FT 0–3 final")
        #expect(try await savedGames(file) == store.games)
    }

    /// Successful broad omissions retain the covered game without counting misses; recovery
    /// comes from the next covering poll (omission → recovery sequence).
    @Test func fullOmissionsRetainCoveredGameWithoutCountingMissesThenPollRecovers() async throws {
        let kickoff = Baseline.alignedKickoff()
        let (store, loader, file) = try await seededBaselineStore(kickoff: kickoff)
        defer { removeCache(file) }
        let omit = Baseline.soccerPayload(kickoff: kickoff, events: [Baseline.secondSoccer()])
        let unchanged = Baseline.soccerPayload(kickoff: kickoff, bradford: Baseline.bradford(), second: Baseline.secondSoccer())
        let clock40 = Baseline.soccerPayload(kickoff: kickoff, bradford: Baseline.bradford(minute: "40'"), second: Baseline.secondSoccer(minute: "40'"))
        await loader.setRoute(matching: Baseline.soccerLeague, steps: [.ok(unchanged), .ok(omit), .ok(clock40)])
        await store.refreshLive()  // Accepted: targeted coverage recorded.
        #expect(store.consecutiveLiveMisses(for: Baseline.bradfordID) == 0)
        await store.refreshLive()  // Completed poll omission: one miss.
        #expect(store.consecutiveLiveMisses(for: Baseline.bradfordID) == 1)
        let revisionBefore = store.gamesRevision

        await loader.setRoute(matching: Baseline.soccerDiscovery, steps: [.ok(omit)])
        await store.refresh()
        #expect(store.game(id: Baseline.bradfordID) != nil)
        #expect(Baseline.scoreLine(store.game(id: Baseline.bradfordID)) == "39' 0–2 live")
        #expect(store.consecutiveLiveMisses(for: Baseline.bradfordID) == 1)  // Full refreshes never count.
        #expect(store.gamesRevision == revisionBefore)
        await store.refresh()
        #expect(store.game(id: Baseline.bradfordID) != nil)
        #expect(store.consecutiveLiveMisses(for: Baseline.bradfordID) == 1)
        #expect(Baseline.feed(store: store, now: Date()).featured.map(\.id).contains(Baseline.bradfordID))

        await store.refreshLive()  // Recovery: present again, clock advances, miss resets.
        #expect(store.consecutiveLiveMisses(for: Baseline.bradfordID) == 0)
        #expect(Baseline.scoreLine(store.game(id: Baseline.bradfordID)) == "40' 0–2 live")
        #expect(try await savedGames(file) == store.games)
    }

    /// Retention is bounded by status: once the covered game is final, a successful omission is
    /// a genuine removal.
    @Test func eventualGenuineRemovalAfterFinal() async throws {
        let kickoff = Baseline.alignedKickoff()
        let (store, loader, file) = try await seededBaselineStore(kickoff: kickoff)
        defer { removeCache(file) }
        await loader.setRoute(matching: Baseline.soccerLeague, steps: [.ok(Baseline.soccerPayload(
            kickoff: kickoff,
            bradford: Baseline.bradford(state: "post", minute: "FT", awayScore: "5"),
            second: Baseline.secondSoccer()))])
        await store.refreshLive()
        #expect(Baseline.scoreLine(store.game(id: Baseline.bradfordID)) == "FT 0–5 final")

        await loader.setRoute(matching: Baseline.soccerDiscovery, steps: [.ok(Baseline.soccerPayload(
            kickoff: kickoff, events: [Baseline.secondSoccer()]))])
        await store.refresh()
        #expect(store.game(id: Baseline.bradfordID) == nil)
        #expect(store.game(id: Baseline.secondID) != nil)
        #expect(try await savedGames(file) == store.games)
    }

    /// Carried #04 advisory through the real store: an empty-string incoming score is missing
    /// data — the cached score survives while the other score and the clock adopt.
    @Test func emptyStringScoreKeepsCachedScoreThroughStore() async throws {
        let kickoff = Baseline.alignedKickoff()
        let (store, loader, file) = try await seededBaselineStore(kickoff: kickoff)
        defer { removeCache(file) }
        await loader.setRoute(matching: Baseline.soccerLeague, steps: [.ok(Baseline.soccerPayload(
            kickoff: kickoff,
            bradford: Baseline.bradford(minute: "40'", awayScore: "3", homeScore: ""),
            second: Baseline.secondSoccer()))])
        await store.refreshLive()
        #expect(Baseline.scoreLine(store.game(id: Baseline.bradfordID)) == "40' 0–3 live")
        #expect(store.gamesRevision == 2)
        #expect(store.consecutiveLiveMisses(for: Baseline.bradfordID) == 0)
        #expect(try await savedGames(file) == store.games)
    }

    /// Coverage is acceptance, not presence: same-id polls with wrong teams are uncovered, so
    /// each completed poll counts one miss (stale after 3) with no revision churn on the game.
    @Test func uncoveredPollCountsMissAndGoesStaleWithoutRevisionChurn() async throws {
        let kickoff = Baseline.alignedKickoff()
        let (store, loader, file) = try await seededBaselineStore(kickoff: kickoff)
        defer { removeCache(file) }
        let wrongTeams = Baseline.EventSpec(
            id: Baseline.bradfordID, awayName: "Wrong City", awayTeamID: "999", awayAbbreviation: "WRG",
            homeName: "Wrongton", homeTeamID: "998", homeAbbreviation: "WRO",
            state: "in", shortDetail: "41'", awayScore: "9", homeScore: "9")
        let payload = Baseline.soccerPayload(
            kickoff: kickoff, bradford: wrongTeams, second: Baseline.secondSoccer())
        await loader.setRoute(matching: Baseline.soccerLeague, steps: [.ok(payload)])
        let soccerQuery = LeagueCatalog.pollQuery(for: store.game(id: Baseline.bradfordID)!.league)
        let identityBefore = Baseline.snapshotIdentity(at: file)
        let seededGame = store.game(id: Baseline.bradfordID)

        for miss in 1...3 {
            await store.refreshLive()
            #expect(store.consecutiveLiveMisses(for: Baseline.bradfordID) == miss)
            #expect(store.game(id: Baseline.bradfordID) == seededGame)
            #expect(store.gamesRevision == 1)
            #expect(Baseline.snapshotIdentity(at: file) == identityBefore)
            let row = store.lastFetchReport?.queries.first { $0.query == soccerQuery }
            #expect(row?.matchedTargetCount == 1 && row?.missingTargetCount == 1 && row?.failedTargetCount == 0)
        }
        #expect(store.staleLiveGameIDs.contains(Baseline.bradfordID))
        #expect(!Baseline.feed(store: store, now: Date()).featured.map(\.id).contains(Baseline.bradfordID))
        #expect(Baseline.feed(store: store, now: Date()).rows.flatMap(\.games).first { $0.id == Baseline.bradfordID }?.away.score == "2")
    }

    /// Verifier blocker regression: poll starts first and accepts a scheduled update while a
    /// discovery that started during the poll is held; that discovery returns live. The accepted
    /// scheduled play must survive on the discovery's identity/metadata (moved start date),
    /// without leaking live scores — and acceptedAfter == discoveryGeneration still protects.
    @Test func acceptedScheduledSurvivesLiveDiscoveryWithMetadataApplied() async throws {
        let kickoff = Baseline.alignedKickoff()
        let seed = Baseline.soccerPayload(
            kickoff: kickoff,
            bradford: Baseline.bradford(state: "pre", minute: "7:00 PM", awayScore: "", homeScore: ""),
            second: Baseline.secondSoccer(state: "pre", minute: "7:00 PM", awayScore: "", homeScore: ""))
        let (store, loader, file) = try await gateStore(kickoff: kickoff, seed: seed, seedScoreLine: "7:00 PM -–- scheduled")
        defer { removeCache(file) }
        defer { releaseGates(loader) }
        await loader.setLeague(Baseline.soccerPayload(
            kickoff: kickoff,
            bradford: Baseline.bradford(state: "pre", minute: "7:30 PM", awayScore: "", homeScore: ""),
            second: Baseline.secondSoccer(state: "pre", minute: "7:00 PM", awayScore: "", homeScore: "")))
        // Discovery: game now live, moved start date (+1 h) — metadata must apply, play must not.
        await loader.setDiscovery(Baseline.soccerPayload(
            kickoff: kickoff.addingTimeInterval(3600),
            bradford: Baseline.bradford(minute: "39'"),
            second: Baseline.secondSoccer()))
        await loader.holdLeague()
        await loader.holdDiscovery()

        let poll = Task { await store.refreshLive() }
        try await loader.waitForStarted(matching: Baseline.soccerLeague, count: 1)
        let full = Task { await store.refresh() }  // Starts during the poll: generation == poll's acceptance stamp.
        try await loader.waitForStarted(matching: Baseline.soccerDiscovery, count: 2)

        // Decoded payloads round-trip through ISO8601 seconds; compare against decoded dates.
        let seedStart = try #require(Baseline.decodedGames(seed).first { $0.id == Baseline.bradfordID }).startDate
        let discoveryStart = seedStart.addingTimeInterval(3600)
        await loader.openLeague()
        await poll.value
        #expect(Baseline.scoreLine(store.game(id: Baseline.bradfordID)) == "7:30 PM -–- scheduled")
        #expect(store.game(id: Baseline.bradfordID)?.startDate == seedStart)
        #expect(store.gamesRevision == 2)

        await loader.openDiscovery()
        await full.value
        let bradford = store.game(id: Baseline.bradfordID)
        #expect(Baseline.scoreLine(bradford) == "7:30 PM -–- scheduled")
        #expect(bradford?.home.score == nil && bradford?.away.score == nil)
        #expect(bradford?.startDate == discoveryStart)  // Discovery metadata applied.
        #expect(store.gamesRevision == 3)  // One publication for the metadata-carrying merge.
        #expect(store.consecutiveLiveMisses(for: Baseline.bradfordID) == 0)
        #expect(try await savedGames(file) == store.games)
    }

    /// Advisory 2 through the store: a newer accepted final keeps its score over an
    /// older-started discovery final carrying a different score.
    @Test func newerAcceptedFinalSurvivesOlderDiscoveryFinal() async throws {
        let kickoff = Baseline.alignedKickoff()
        let (store, loader, file) = try await gateStore(kickoff: kickoff)
        defer { removeCache(file) }
        defer { releaseGates(loader) }
        await loader.setLeague(Baseline.soccerPayload(
            kickoff: kickoff,
            bradford: Baseline.bradford(state: "post", minute: "FT", awayScore: "5"),
            second: Baseline.secondSoccer(minute: "40'")))
        await loader.setDiscovery(Baseline.soccerPayload(
            kickoff: kickoff,
            bradford: Baseline.bradford(state: "post", minute: "FT", awayScore: "4"),
            second: Baseline.secondSoccer()))
        await loader.holdDiscovery()

        let full = Task { await store.refresh() }
        try await loader.waitForStarted(matching: Baseline.soccerDiscovery, count: 2)
        let poll = Task { await store.refreshLive() }
        await poll.value
        #expect(Baseline.scoreLine(store.game(id: Baseline.bradfordID)) == "FT 0–5 final")
        #expect(store.gamesRevision == 2)

        await loader.openDiscovery()
        await full.value
        #expect(Baseline.scoreLine(store.game(id: Baseline.bradfordID)) == "FT 0–5 final")
        #expect(Baseline.scoreLine(store.game(id: Baseline.secondID)) == "40' 1–1 live")
        #expect(store.gamesRevision == 2)
        #expect(try await savedGames(file) == store.games)
    }

    /// Last-lease loss during an overlapped poll fences it out entirely (epoch), even though its
    /// generation is newer than the in-flight discovery's; the discovery then applies normally.
    @Test func lastLeaseLossDuringOverlappedPollDiscardsIt() async throws {
        let kickoff = Baseline.alignedKickoff()
        let (store, loader, file) = try await gateStore(kickoff: kickoff)
        defer { removeCache(file) }
        defer { releaseGates(loader) }
        await loader.setDiscovery(Baseline.soccerPayload(
            kickoff: kickoff,
            bradford: Baseline.bradford(state: "post", minute: "FT", awayScore: "5"),
            second: Baseline.secondSoccer()))
        await loader.setLeague(Baseline.soccerPayload(
            kickoff: kickoff,
            bradford: Baseline.bradford(minute: "68'", awayScore: "3"),
            second: Baseline.secondSoccer()))
        await loader.holdDiscovery()
        await loader.holdLeague()

        let full = Task { await store.refresh() }
        try await loader.waitForStarted(matching: Baseline.soccerDiscovery, count: 2)
        let poll = Task { await store.refreshLive() }
        try await loader.waitForStarted(matching: Baseline.soccerLeague, count: 1)

        let owner = UUID()
        store.setLiveContentVisible(true, owner: owner)
        store.setLiveContentVisible(false, owner: owner)  // Last lease loss bumps the epoch.

        await loader.openLeague()
        await poll.value
        #expect(store.lastDiscardedPollReason == .cancelled)
        #expect(Baseline.scoreLine(store.game(id: Baseline.bradfordID)) == "39' 0–2 live")
        #expect(store.gamesRevision == 1)
        #expect(store.consecutiveLiveMisses(for: Baseline.bradfordID) == 0)

        await loader.openDiscovery()
        await full.value
        #expect(Baseline.scoreLine(store.game(id: Baseline.bradfordID)) == "FT 0–5 final")
        #expect(store.gamesRevision == 2)
        #expect(try await savedGames(file) == store.games)
    }
}
