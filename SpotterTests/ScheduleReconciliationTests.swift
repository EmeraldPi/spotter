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

    // MARK: #07 targeted fetch through the real store

    private var cfbLeague: League {
        League(id: "football/college-football", sport: .football, slug: "college-football", name: "NCAA Football", abbreviation: "NCAAF")
    }

    private func cfbCachedGame(kickoff: Date) -> Game {
        func competitor(_ teamID: String, name: String, score: String, isHome: Bool) -> Competitor {
            Competitor(
                key: TeamKey(leagueID: cfbLeague.id, teamID: teamID),
                displayName: name, shortName: name, abbreviation: name,
                location: nil, colorHex: nil, alternateColorHex: nil,
                logoURL: nil, logoDarkURL: nil, score: score, isHome: isHome)
        }
        return Game(
            id: "4017001", league: cfbLeague, startDate: kickoff,
            name: "MTSU at Auburn", shortName: "MTSU @ AUB",
            status: GameStatus(state: .live, shortDetail: "Q3", detail: "Q3 5:00"),
            away: competitor("2417", name: "MTSU", score: "10", isHome: false),
            home: competitor("2", name: "Auburn", score: "21", isHome: true),
            broadcasts: [])
    }

    private func cfbSitePayload(homeTeamID: String, homeScore: String, awayScore: String, detail: String) -> Data {
        Data(
            """
            {"leagues":[{"slug":"college-football","name":"NCAA Football","abbreviation":"NCAAF"}],"events":[{"id":"4017001","date":"2026-11-17T19:00:00Z","name":"MTSU at Auburn","shortName":"MTSU @ AUB","status":{"type":{"state":"in","shortDetail":"Q3","detail":"\(detail)"}},"competitions":[{"competitors":[{"id":"2417","homeAway":"away","score":"\(awayScore)","team":{"id":"2417","displayName":"MTSU"}},{"id":"\(homeTeamID)","homeAway":"home","score":"\(homeScore)","team":{"id":"\(homeTeamID)","displayName":"Home Team"}}]}]}]}
            """.utf8)
    }

    /// Deterministic CFB kickoff (#07 verifier correction): usually now−1h, but college football
    /// plans onto its Eastern slate with a 2h adjacent-date window, so a plain now−1h kickoff
    /// near Eastern midnight would plan two site requests and break the request-count pins.
    /// Near an Eastern midnight the kickoff clamps back to 21:30 ET the previous evening
    /// (early window) or 20:00 ET the same day (late window): always at least 2h from both
    /// Eastern midnights (planner emits exactly one date) and always well inside football's
    /// strict 6h live ceiling at poll time. The planner derivation is a pure function of the
    /// returned instant, so the exact-2h boundaries are deterministic.
    private func cfbKickoff(now: Date = Date()) -> Date {
        var etCalendar = Calendar(identifier: .gregorian)
        etCalendar.timeZone = TimeZone(identifier: "America/New_York")!
        let candidate = now.addingTimeInterval(-3600)
        let dayStart = etCalendar.startOfDay(for: candidate)
        guard let nextDayStart = etCalendar.date(byAdding: .day, value: 1, to: dayStart) else {
            return candidate
        }
        let sinceMidnight = candidate.timeIntervalSince(dayStart)
        let untilMidnight = nextDayStart.timeIntervalSince(candidate)
        let safeWindow: TimeInterval = 2 * 3600
        if sinceMidnight >= safeWindow && untilMidnight >= safeWindow { return candidate }
        if sinceMidnight < safeWindow {
            return dayStart.addingTimeInterval(-2.5 * 3600)  // Yesterday 21:30 ET.
        }
        return dayStart.addingTimeInterval(20 * 3600)  // Today 20:00 ET (19:00–21:00 local on DST days).
    }

    private func cfbStore(kickoff: Date, steps: [GatedScheduleLoader.Step]) async -> (ScheduleStore, GatedScheduleLoader) {
        let loader = GatedScheduleLoader(payload: Data())
        await loader.setRoute(matching: "college-football/scoreboard", steps: steps)
        let clock = ManualPlaybackClock()
        let store = ScheduleStore(
            previewGames: [cfbCachedGame(kickoff: kickoff)],
            client: ESPNScheduleClient(loader: loader, sleep: { _ in }),
            sleep: { try await clock.sleep($0) }, elapsed: { clock.now })
        return (store, loader)
    }

    /// Uncovered-merge recovery (#07): the targeted site response carries the wrong opponent
    /// for the event ID, so the #04 merge rejects it; the same refresh then runs exactly one
    /// bounded original poll-query fallback (per-day CFB query, two legs) and accepts its
    /// valid copy by team ID. One coverage outcome: zero misses, verified.
    @Test func wrongOpponentSitePollRecoversThroughBoundedFallbackInSameRefresh() async throws {
        let kickoff = cfbKickoff()
        let wrong = cfbSitePayload(homeTeamID: "9999", homeScore: "99", awayScore: "10", detail: "Q3 4:59")
        let valid = cfbSitePayload(homeTeamID: "2", homeScore: "24", awayScore: "13", detail: "Q3 4:59")
        let (store, loader) = await cfbStore(kickoff: kickoff, steps: [.ok(wrong), .ok(valid), .ok(valid)])
        #expect(store.gamesRevision == 1)

        await store.refreshLive()

        let urls = await loader.startedURLs
        #expect(urls.count == 3)  // One targeted site request, then the two fallback legs.
        let plan = ScheduleRequestPlanner.plan(
            targets: [
                ScheduleRequestPlanner.Target(
                    eventID: "4017001", sport: .football, leagueSlug: "college-football",
                    scheduledStart: kickoff)
            ],
            calendar: .current)
        #expect(plan.requests.count == 1)
        #expect(urls.first == plan.requests.first?.url.absoluteString)
        #expect(urls.dropFirst().allSatisfy { $0.contains("/sports/football/college-football/scoreboard") })
        let game = store.game(id: "4017001")
        #expect(game?.home.score == "24" && game?.away.score == "13")
        #expect(game?.status.detail == "Q3 4:59")
        #expect(game?.home.key.teamID == "2" && game?.away.key.teamID == "2417")
        #expect(store.consecutiveLiveMisses(for: "4017001") == 0)
        #expect(store.liveCoverageByGameID["4017001"] == ScheduleStore.LiveCoverage(consecutiveMisses: 0, verified: true))
        #expect(store.gamesRevision == 2)  // Only the fallback publication changed games.
        let report = try #require(store.lastFetchReport)
        #expect(report.queries.count == 2)
        #expect(report.queries.first?.matchedTargetCount == 0)
        #expect(report.queries.first?.missingTargetCount == 1)
        #expect(report.queries.last?.requestCount == 2)
        #expect(report.queries.last?.matchedTargetCount == 1)
    }

    /// When the targeted site response validly covers the game, no fallback request is made.
    @Test func coveredSitePollMakesNoFallbackRequest() async throws {
        let kickoff = cfbKickoff()
        let valid = cfbSitePayload(homeTeamID: "2", homeScore: "24", awayScore: "13", detail: "Q3 4:59")
        let (store, loader) = await cfbStore(kickoff: kickoff, steps: [.ok(valid)])

        await store.refreshLive()

        #expect(await loader.startedURLs.count == 1)
        #expect(store.game(id: "4017001")?.home.score == "24")
        #expect(store.consecutiveLiveMisses(for: "4017001") == 0)
        #expect(store.gamesRevision == 2)
        #expect(store.lastFetchReport?.queries.count == 1)
        #expect(store.lastFetchReport?.queries.first?.matchedTargetCount == 1)
    }

    /// Determinism pin (#07 verifier correction): at every Eastern boundary instant the derived
    /// kickoff is in the past, inside football's 6h live ceiling, at least 2h from both Eastern
    /// midnights, and plans exactly one site request — so the count assertions above hold at
    /// any wall-clock time, including 23:00–03:00 ET.
    @Test func cfbKickoffStaysSingleRequestAtEasternBoundaries() {
        var etCalendar = Calendar(identifier: .gregorian)
        etCalendar.timeZone = TimeZone(identifier: "America/New_York")!
        func etDate(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int) -> Date {
            etCalendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
        }
        let probes = [
            etDate(2026, 11, 18, 0, 30),   // Early window: clamp to yesterday 21:30 ET.
            etDate(2026, 11, 18, 2, 30),   // Early window, latest: age 5h at clamp.
            etDate(2026, 11, 18, 3, 0),    // Boundary: candidate exactly 2h after midnight.
            etDate(2026, 11, 18, 3, 30),   // Normal path resumes.
            etDate(2026, 11, 18, 12, 0),   // Midday normal path.
            etDate(2026, 11, 18, 22, 30),  // Late window begins (candidate 21:30, still safe).
            etDate(2026, 11, 18, 23, 30),  // Late window: clamp to today 20:00 ET.
            etDate(2026, 3, 8, 1, 30),     // Spring-forward night.
            etDate(2026, 11, 1, 23, 30),   // Fall-back night.
        ]
        for now in probes {
            let kickoff = cfbKickoff(now: now)
            #expect(kickoff <= now)
            #expect(now.timeIntervalSince(kickoff) < 6 * 3600)  // Strict football live ceiling.
            let dayStart = etCalendar.startOfDay(for: kickoff)
            let nextDayStart = etCalendar.date(byAdding: .day, value: 1, to: dayStart)!
            #expect(kickoff.timeIntervalSince(dayStart) >= 2 * 3600)
            #expect(nextDayStart.timeIntervalSince(kickoff) >= 2 * 3600)
            let plan = ScheduleRequestPlanner.plan(
                targets: [
                    ScheduleRequestPlanner.Target(
                        eventID: "4017001", sport: .football, leagueSlug: "college-football",
                        scheduledStart: kickoff)
                ],
                calendar: etCalendar)
            #expect(plan.requests.count == 1)
        }
    }

    /// Preservation (#07): with no site-eligible target the planner yields no site requests and
    /// the store stays on the original poll path — exactly the eng.1 header poll request.
    @Test func soccerPollWithNoSiteRequestsPreservesOriginalPath() async throws {
        let kickoff = Baseline.alignedKickoff()
        let (store, loader, file) = try await gateStore(kickoff: kickoff)
        defer { removeCache(file) }
        defer { releaseGates(loader) }
        await loader.setLeague(Baseline.soccerPayload(
            kickoff: kickoff,
            events: [Baseline.bradford(minute: "68'", awayScore: "3"), Baseline.secondSoccer()]))
        let before = await loader.startedURLs.count

        await store.refreshLive()

        let all = await loader.startedURLs
        let pollURLs = Array(all.dropFirst(before))
        let expected = ScheduleRequestBuilder.urls(
            for: LeagueCatalog.pollQuery(sport: .soccer, leagueSlug: "eng.1"),
            now: Date(), calendar: .current).map(\.absoluteString)
        #expect(pollURLs == expected)
        #expect(!pollURLs.contains { $0.contains("/sports/") })
        #expect(Baseline.scoreLine(store.game(id: Baseline.bradfordID)) == "68' 0–3 live")
        #expect(store.lastFetchReport?.queries.map(\.query) == [LeagueQuery(sport: .soccer, leagueSlug: "eng.1")])
    }
}
