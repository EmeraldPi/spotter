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
        // #10: the #05 gate tests pin reconciliation semantics on the original soccer
        // header poll path, so `eng.1` eligibility is removed here (other leagues keep
        // production routing). `eng.1` site routing is pinned by the #10 tests below.
        let store = ScheduleStore(
            client: ESPNScheduleClient(loader: loader, sleep: { _ in }),
            cache: cache, sleep: { try await clock.sleep($0) }, elapsed: { clock.now },
            siteScoreboardEligibleLeagues: Baseline.soccerHeaderEligibility)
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
        // Same #10 seam as `gateStore`: header-path subject, `eng.1` eligibility removed.
        let store = Baseline.makeStore(loader: loader, cache: cache, clock: clock, eligibleLeagues: Baseline.soccerHeaderEligibility)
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

    /// Preservation (#07/#10): with no site-eligible target the planner yields no site
    /// requests and the store stays on the original poll path. Since #10 `eng.1` IS
    /// eligible, the subject is now an unverified soccer slug (`uefa.champions_league`,
    /// no in-repo provenance): exactly its header poll request(s), no `/sports/` URL.
    @Test func unverifiedSoccerSlugPollPreservesOriginalHeaderPath() async throws {
        let kickoff = Baseline.utcSafeKickoff()
        let league = League(id: "soccer/uefa.champions_league", sport: .soccer, slug: "uefa.champions_league", name: "Champions League", abbreviation: "UCL")
        func competitor(_ teamID: String, name: String, score: String, isHome: Bool) -> Competitor {
            Competitor(
                key: TeamKey(leagueID: league.id, teamID: teamID),
                displayName: name, shortName: name, abbreviation: name,
                location: nil, colorHex: nil, alternateColorHex: nil,
                logoURL: nil, logoDarkURL: nil, score: score, isHome: isHome)
        }
        let cached = Game(
            id: "7042", league: league, startDate: kickoff,
            name: "Away Club at Home Club", shortName: "AWY @ HOM",
            status: GameStatus(state: .live, shortDetail: "39'", detail: "39'"),
            away: competitor("11", name: "Away Club", score: "0", isHome: false),
            home: competitor("22", name: "Home Club", score: "1", isHome: true),
            broadcasts: [])
        let headerPayload = Baseline.header(
            sport: "soccer", slug: "uefa.champions_league", leagueName: "Champions League", abbreviation: "UCL",
            kickoff: kickoff, events: [
                Baseline.EventSpec(id: "7042", awayName: "Away Club", awayTeamID: "11", awayAbbreviation: "AWY", homeName: "Home Club", homeTeamID: "22", homeAbbreviation: "HOM", state: "in", shortDetail: "40'", awayScore: "0", homeScore: "1")
            ])
        let loader = GatedScheduleLoader(payload: Baseline.emptyHeader)
        await loader.setRoute(matching: "league=uefa.champions_league", steps: [.ok(headerPayload)])
        let clock = ManualPlaybackClock()
        let store = ScheduleStore(
            previewGames: [cached],
            client: ESPNScheduleClient(loader: loader, sleep: { _ in }),
            sleep: { try await clock.sleep($0) }, elapsed: { clock.now })

        await store.refreshLive()

        let expected = ScheduleRequestBuilder.urls(
            for: LeagueCatalog.pollQuery(sport: .soccer, leagueSlug: "uefa.champions_league"),
            now: Date(), calendar: .current).map(\.absoluteString)
        #expect(await loader.startedURLs == expected)
        #expect(!(await loader.startedURLs).contains { $0.contains("/sports/") })
        #expect(store.game(id: "7042")?.status.detail == "40'")
        #expect(store.consecutiveLiveMisses(for: "7042") == 0)
        #expect(store.lastFetchReport?.queries.map(\.query) == [LeagueQuery(sport: .soccer, leagueSlug: "uefa.champions_league")])
    }

    // MARK: #08 NCAAM pilot through the real store

    private var ncaamLeague: League {
        League(id: "basketball/mens-college-basketball", sport: .basketball, slug: "mens-college-basketball", name: "Men's College Basketball", abbreviation: "NCAAM")
    }

    private var nbaLeague: League {
        League(id: "basketball/nba", sport: .basketball, slug: "nba", name: "NBA", abbreviation: "NBA")
    }

    private func cachedCompetitor(leagueID: String, teamID: String, name: String, score: String?, isHome: Bool) -> Competitor {
        Competitor(
            key: TeamKey(leagueID: leagueID, teamID: teamID),
            displayName: name, shortName: name, abbreviation: name,
            location: nil, colorHex: nil, alternateColorHex: nil,
            logoURL: nil, logoDarkURL: nil, score: score, isHome: isHome)
    }

    private func ncaamGame(
        id: String, startDate: Date, state: GameState, shortDetail: String, detail: String,
        awayTeamID: String, awayName: String, awayScore: String?,
        homeTeamID: String, homeName: String, homeScore: String?
    ) -> Game {
        Game(
            id: id, league: ncaamLeague, startDate: startDate,
            name: "\(awayName) at \(homeName)", shortName: "\(awayName) @ \(homeName)",
            status: GameStatus(state: state, shortDetail: shortDetail, detail: detail),
            away: cachedCompetitor(leagueID: ncaamLeague.id, teamID: awayTeamID, name: awayName, score: awayScore, isHome: false),
            home: cachedCompetitor(leagueID: ncaamLeague.id, teamID: homeTeamID, name: homeName, score: homeScore, isHome: true),
            broadcasts: [])
    }

    private struct NCAAMEventSpec {
        var id: String
        var date: String
        var awayTeamID: String
        var awayScore: String
        var homeTeamID: String
        var homeScore: String
        var state: String
        var shortDetail: String
        var detail: String
    }

    private func ncaamSitePayload(events: [NCAAMEventSpec], slug: String = "mens-college-basketball") -> Data {
        let objects = events.map { event in
            """
            {"id":"\(event.id)","date":"\(event.date)","name":"Game \(event.id)","shortName":"G \(event.id)","status":{"type":{"state":"\(event.state)","shortDetail":"\(event.shortDetail)","detail":"\(event.detail)"}},"competitions":[{"competitors":[{"id":"\(event.awayTeamID)","homeAway":"away","score":"\(event.awayScore)","team":{"id":"\(event.awayTeamID)","displayName":"Away \(event.awayTeamID)"}},{"id":"\(event.homeTeamID)","homeAway":"home","score":"\(event.homeScore)","team":{"id":"\(event.homeTeamID)","displayName":"Home \(event.homeTeamID)"}}]}]}
            """
        }
        return Data("{\"leagues\":[{\"slug\":\"\(slug)\"}],\"events\":[\(objects.joined(separator: ","))]}".utf8)
    }

    private func easternCalendar() -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        return calendar
    }

    /// Deterministic NCAAM live kickoff (#08, DST-corrected #09 verifier): usually now−1h,
    /// clamped so the Eastern-slate plan is exactly one site request (at least 2h from both
    /// Eastern midnights — the planner emits an adjacent date only strictly inside 2h) and
    /// the age stays strictly inside basketball's 5h live ceiling. Clamps are absolute
    /// intervals from the bracketing midnights, calendar-aware on 23h/24h/25h days:
    /// early clamp exactly `dayStart−2h` (branch implies now < dayStart+3h, so age <5h
    /// strictly, distance exactly 2h = single request); late clamp `nextDayStart−2.5h`
    /// (the old `dayStart+20h` aged to 5.5h at Nov 2 00:30 EST on the 25h fall-back day;
    /// −2.5h from the next midnight keeps age <3.5h and distance ≥2.5h on every day length).
    /// Mirrored by `ScheduleBaseline.easternSafeKickoff` (pinned equal below).
    private func ncaamKickoff(now: Date = Date()) -> Date {
        let calendar = easternCalendar()
        let candidate = now.addingTimeInterval(-3600)
        let dayStart = calendar.startOfDay(for: candidate)
        guard let nextDayStart = calendar.date(byAdding: .day, value: 1, to: dayStart) else { return candidate }
        let safe: TimeInterval = 2 * 3600
        if candidate.timeIntervalSince(dayStart) >= safe, nextDayStart.timeIntervalSince(candidate) >= safe {
            return candidate
        }
        if candidate.timeIntervalSince(dayStart) < safe {
            return dayStart.addingTimeInterval(-safe)
        }
        return nextDayStart.addingTimeInterval(-2.5 * 3600)
    }

    /// Deterministic NCAAM tipoff start: usually now+5min (inside the 15min poll window), clamped
    /// to the same single-request Eastern positions as `ncaamKickoff`; clamped values are scheduled
    /// starts in the recent past, still inside the poll window's −6h bound.
    private func ncaamTipoffStart(now: Date = Date()) -> Date {
        let calendar = easternCalendar()
        let candidate = now.addingTimeInterval(300)
        let dayStart = calendar.startOfDay(for: candidate)
        guard let nextDayStart = calendar.date(byAdding: .day, value: 1, to: dayStart) else { return candidate }
        let safe: TimeInterval = 2 * 3600
        if candidate.timeIntervalSince(dayStart) >= safe, nextDayStart.timeIntervalSince(candidate) >= safe {
            return candidate
        }
        if candidate.timeIntervalSince(dayStart) < safe {
            return dayStart.addingTimeInterval(-safe)
        }
        return dayStart.addingTimeInterval(20 * 3600)
    }

    private func ncaamStore(
        games: [Game], loader: GatedScheduleLoader,
        eligibleLeagues: Set<ScoreboardLeagueKey> = LeagueCatalog.siteScoreboardEligibleLeagues
    ) -> ScheduleStore {
        let clock = ManualPlaybackClock()
        return ScheduleStore(
            previewGames: games,
            client: ESPNScheduleClient(loader: loader, sleep: { _ in }),
            sleep: { try await clock.sleep($0) }, elapsed: { clock.now },
            siteScoreboardEligibleLeagues: eligibleLeagues)
    }

    /// Bounded wait for the first incremental diagnostic entry (#09 verifier): yields at
    /// most 2000 times, then returns false so the caller records a failure with a
    /// diagnostics dump and still releases held peers — a stuck poll fails fast instead
    /// of hanging the suite (no unbounded yield loops).
    private func waitForFirstDiagnosticEntry(store: ScheduleStore) async -> Bool {
        var spins = 0
        while store.diagnosticLogEntries.isEmpty && spins < 2000 {
            await Task.yield()
            spins += 1
        }
        return !store.diagnosticLogEntries.isEmpty
    }

    /// Determinism pin (#08, extended #09 verifier): at every probed instant on a normal
    /// Eastern day and both DST transition days — through 26h so the Nov 2 00:00–01:00 EST
    /// window after the 25h fall-back day is covered — the derived live kickoff and tipoff
    /// start are inside their poll windows and each plans exactly one site request. The
    /// kickoff additionally asserts strict age <5h, ≥2h from both bracketing midnights,
    /// and equality with the baseline harness's `easternSafeKickoff` derivation.
    @Test func ncaamKickoffAndTipoffStaySingleRequestAtEasternBoundaries() {
        let calendar = easternCalendar()
        func dayStart(_ year: Int, _ month: Int, _ day: Int) -> Date {
            calendar.date(from: DateComponents(year: year, month: month, day: day))!
        }
        for start in [dayStart(2026, 11, 18), dayStart(2026, 3, 8), dayStart(2026, 11, 1)] {
            for step in stride(from: 600.0, through: 26 * 3600, by: 1800) {
                let now = start.addingTimeInterval(step)
                let kickoff = ncaamKickoff(now: now)
                #expect(kickoff <= now)
                #expect(now.timeIntervalSince(kickoff) < 5 * 3600)  // Strict basketball live ceiling.
                let kickoffDayStart = calendar.startOfDay(for: kickoff)
                let kickoffNextDayStart = calendar.date(byAdding: .day, value: 1, to: kickoffDayStart)!
                #expect(kickoff.timeIntervalSince(kickoffDayStart) >= 2 * 3600)
                #expect(kickoffNextDayStart.timeIntervalSince(kickoff) >= 2 * 3600)
                #expect(ScheduleBaseline.easternSafeKickoff(now: now) == kickoff)
                let livePlan = ScheduleRequestPlanner.plan(
                    targets: [
                        ScheduleRequestPlanner.Target(
                            eventID: "401925879", sport: .basketball, leagueSlug: "mens-college-basketball",
                            scheduledStart: kickoff)
                    ],
                    calendar: .current)
                #expect(livePlan.requests.count == 1)
                let tipoff = ncaamTipoffStart(now: now)
                #expect(tipoff <= now.addingTimeInterval(15 * 60))
                #expect(tipoff >= now.addingTimeInterval(-6 * 3600))
                let tipoffPlan = ScheduleRequestPlanner.plan(
                    targets: [
                        ScheduleRequestPlanner.Target(
                            eventID: "401925880", sport: .basketball, leagueSlug: "mens-college-basketball",
                            scheduledStart: tipoff)
                    ],
                    calendar: .current)
                #expect(tipoffPlan.requests.count == 1)
            }
        }
    }

    /// #08 core: two live NCAAM games share one single-date `groups=50` site request; the
    /// clock-only update publishes incrementally while a held NBA peer is still in flight.
    /// Steady poll: 1 site request for 2 games — the same request count as the original
    /// single header poll query (see odd doc table). (#09: NBA is now site-eligible too, so
    /// the held peer is its site request instead of its former header poll request.)
    @Test func twoNCAAMGamesShareOneSiteQueryAndPublishWhileNBAPeerIsHeld() async throws {
        let kickoff = ncaamKickoff()
        let iso = ISO8601DateFormatter().string(from: kickoff)
        let first = ncaamGame(
            id: "401925879", startDate: kickoff, state: .live, shortDetail: "Q2", detail: "Q2 3:41",
            awayTeamID: "2250", awayName: "Gonzaga", awayScore: "38",
            homeTeamID: "26", homeName: "UCLA", homeScore: "41")
        let second = ncaamGame(
            id: "401906851", startDate: kickoff, state: .live, shortDetail: "Q1", detail: "Q1 7:12",
            awayTeamID: "2168", awayName: "Dayton", awayScore: "30",
            homeTeamID: "130", homeName: "Michigan", homeScore: "33")
        let nba = Game(
            id: Baseline.nbaID, league: nbaLeague, startDate: kickoff,
            name: "Harbor City at Capital", shortName: "HAR @ CAP",
            status: GameStatus(state: .live, shortDetail: "Q2", detail: "Q2"),
            away: cachedCompetitor(leagueID: nbaLeague.id, teamID: "905", name: "Harbor City", score: "40", isHome: false),
            home: cachedCompetitor(leagueID: nbaLeague.id, teamID: "906", name: "Capital", score: "38", isHome: true),
            broadcasts: [])
        let sitePayload = ncaamSitePayload(events: [
            NCAAMEventSpec(id: "401925879", date: iso, awayTeamID: "2250", awayScore: "38", homeTeamID: "26", homeScore: "41", state: "in", shortDetail: "Q2", detail: "Q2 3:40"),
            NCAAMEventSpec(id: "401906851", date: iso, awayTeamID: "2168", awayScore: "30", homeTeamID: "130", homeScore: "33", state: "in", shortDetail: "Q1", detail: "Q1 7:11"),
        ])
        // Header-shaped equivalent of the same two games, for the #08 before/after byte table.
        let headerPayload = Baseline.header(
            sport: "basketball", slug: "mens-college-basketball", leagueName: "Men's College Basketball",
            abbreviation: "NCAAM", kickoff: kickoff, events: [
                Baseline.EventSpec(id: "401925879", awayName: "Gonzaga", awayTeamID: "2250", awayAbbreviation: "GONZ", homeName: "UCLA", homeTeamID: "26", homeAbbreviation: "UCLA", state: "in", shortDetail: "Q2 3:40", awayScore: "38", homeScore: "41"),
                Baseline.EventSpec(id: "401906851", awayName: "Dayton", awayTeamID: "2168", awayAbbreviation: "DAY", homeName: "Michigan", homeTeamID: "130", homeAbbreviation: "MICH", state: "in", shortDetail: "Q1 7:11", awayScore: "30", homeScore: "33"),
            ])
        let nbaSitePayload = ncaamSitePayload(events: [
            NCAAMEventSpec(id: Baseline.nbaID, date: iso, awayTeamID: "905", awayScore: "42", homeTeamID: "906", homeScore: "38", state: "in", shortDetail: "Q2", detail: "Q2 5:00"),
        ], slug: "nba")
        let loader = GatedScheduleLoader(payload: Baseline.emptyHeader)
        await loader.setRoute(matching: "/sports/basketball/mens-college-basketball/scoreboard", steps: [.ok(sitePayload)])
        await loader.setRoute(matching: "/sports/basketball/nba/scoreboard", steps: [.ok(nbaSitePayload)])
        await loader.setRoute(matching: "league=mens-college-basketball", steps: [.ok(Baseline.emptyHeader)])
        let store = ncaamStore(games: [first, second, nba], loader: loader)
        #expect(store.gamesRevision == 1)
        let bytesBefore = await loader.responseBytes
        await loader.hold(matching: "/sports/basketball/nba/scoreboard")
        defer { Task { await loader.releaseHeld() } }

        let poll = Task { await store.refreshLive() }
        // Query completion follows the incremental callback (same seam as ScheduleStoreTests).
        #expect(await waitForFirstDiagnosticEntry(store: store), "first diagnostic entry arrived; log: \(store.diagnosticLogEntries)")

        // Clock-only updates are already published; scores unchanged; held NBA peer untouched.
        #expect(store.game(id: "401925879")?.status.detail == "Q2 3:40")
        #expect(store.game(id: "401906851")?.status.detail == "Q1 7:11")
        #expect(store.game(id: "401925879")?.away.score == "38" && store.game(id: "401925879")?.home.score == "41")
        #expect(store.game(id: Baseline.nbaID)?.away.score == "40")
        #expect(store.gamesRevision == 2)
        #expect(store.consecutiveLiveMisses(for: "401925879") == 0)
        #expect(store.consecutiveLiveMisses(for: "401906851") == 0)
        #expect(await loader.responseBytes - bytesBefore == sitePayload.count)

        await loader.releaseHeld()
        await poll.value

        #expect(store.game(id: Baseline.nbaID)?.away.score == "42")
        #expect(store.game(id: Baseline.nbaID)?.status.detail == "Q2 5:00")
        #expect(store.gamesRevision == 3)
        let urls = await loader.startedURLs
        let siteURLs = urls.filter { $0.contains("/sports/basketball/mens-college-basketball/scoreboard") }
        let plan = ScheduleRequestPlanner.plan(
            targets: [
                ScheduleRequestPlanner.Target(eventID: "401925879", sport: .basketball, leagueSlug: "mens-college-basketball", scheduledStart: kickoff),
                ScheduleRequestPlanner.Target(eventID: "401906851", sport: .basketball, leagueSlug: "mens-college-basketball", scheduledStart: kickoff),
            ],
            calendar: .current)
        #expect(plan.requests.count == 1)
        #expect(siteURLs == [plan.requests[0].url.absoluteString])
        #expect(siteURLs.first?.contains("&groups=50&limit=500") == true)
        #expect(urls.filter { $0.contains("league=mens-college-basketball") }.isEmpty)  // Covered: no fallback.
        #expect(urls.filter { $0.contains("league=nba") }.isEmpty)  // #09: NBA plans site, never its old header query.
        #expect(urls.filter { $0.contains("/sports/basketball/nba/scoreboard") }.count == 1)
        #expect(store.lastFetchReport?.queries.count == 2)
        print("NCAAM #08 steady poll (2 games): site \(sitePayload.count) bytes/1 request; header-equivalent \(headerPayload.count) bytes/1 request")
    }

    /// #08: tipoff (scheduled → live) and final both arrive through the site scoreboard on the
    /// same store, with no fallback request and no coverage miss.
    @Test func ncaamTipoffThenFinalArriveThroughSiteScoreboard() async throws {
        let start = ncaamTipoffStart()
        let iso = ISO8601DateFormatter().string(from: start)
        let scheduled = ncaamGame(
            id: "401925880", startDate: start, state: .scheduled, shortDetail: "7:00 PM", detail: "7:00 PM",
            awayTeamID: "2250", awayName: "Gonzaga", awayScore: nil,
            homeTeamID: "26", homeName: "UCLA", homeScore: nil)
        let livePayload = ncaamSitePayload(events: [
            NCAAMEventSpec(id: "401925880", date: iso, awayTeamID: "2250", awayScore: "5", homeTeamID: "26", homeScore: "7", state: "in", shortDetail: "Q1", detail: "Q1 19:48")
        ])
        let finalPayload = ncaamSitePayload(events: [
            NCAAMEventSpec(id: "401925880", date: iso, awayTeamID: "2250", awayScore: "71", homeTeamID: "26", homeScore: "68", state: "post", shortDetail: "Final", detail: "Final")
        ])
        let loader = GatedScheduleLoader(payload: Baseline.emptyHeader)
        await loader.setRoute(matching: "/sports/basketball/mens-college-basketball/scoreboard", steps: [.ok(livePayload), .ok(finalPayload)])
        await loader.setRoute(matching: "league=mens-college-basketball", steps: [.ok(Baseline.emptyHeader)])
        let store = ncaamStore(games: [scheduled], loader: loader)

        await store.refreshLive()
        let live = store.game(id: "401925880")
        #expect(live?.status.state == .live)
        #expect(live?.status.detail == "Q1 19:48")
        #expect(live?.away.score == "5" && live?.home.score == "7")
        #expect(store.consecutiveLiveMisses(for: "401925880") == 0)

        await store.refreshLive()
        let final = store.game(id: "401925880")
        #expect(final?.status.state == .final)
        #expect(final?.away.score == "71" && final?.home.score == "68")
        #expect(store.consecutiveLiveMisses(for: "401925880") == 0)
        #expect(!store.staleLiveGameIDs.contains("401925880"))
        let urls = await loader.startedURLs
        #expect(urls.filter { $0.contains("/sports/basketball/mens-college-basketball/scoreboard") }.count == 2)
        #expect(urls.filter { $0.contains("league=mens-college-basketball") }.isEmpty)
    }

    /// #08: the first three completed polls that miss the game (empty site response, empty
    /// bounded fallback) count one miss each and flip it to Update delayed with no revision
    /// churn; the next valid site response resets coverage and clears the treatment.
    @Test func threeMissesFlipNCAAMGameToUpdateDelayedThenRecoveryResets() async throws {
        let kickoff = ncaamKickoff()
        let iso = ISO8601DateFormatter().string(from: kickoff)
        let game = ncaamGame(
            id: "401925879", startDate: kickoff, state: .live, shortDetail: "Q2", detail: "Q2 3:41",
            awayTeamID: "2250", awayName: "Gonzaga", awayScore: "38",
            homeTeamID: "26", homeName: "UCLA", homeScore: "41")
        let emptySite = Data(#"{"leagues":[{"slug":"mens-college-basketball"}],"events":[]}"#.utf8)
        let validPayload = ncaamSitePayload(events: [
            NCAAMEventSpec(id: "401925879", date: iso, awayTeamID: "2250", awayScore: "38", homeTeamID: "26", homeScore: "41", state: "in", shortDetail: "Q2", detail: "Q2 3:40")
        ])
        let loader = GatedScheduleLoader(payload: Baseline.emptyHeader)
        await loader.setRoute(matching: "/sports/basketball/mens-college-basketball/scoreboard", steps: [.ok(emptySite), .ok(emptySite), .ok(emptySite), .ok(validPayload)])
        await loader.setRoute(matching: "league=mens-college-basketball", steps: [.ok(Baseline.emptyHeader)])
        let store = ncaamStore(games: [game], loader: loader)
        let seededGame = store.game(id: "401925879")

        for miss in 1...3 {
            let before = await loader.startedURLs.count
            await store.refreshLive()
            let delta = Array((await loader.startedURLs).dropFirst(before))
            #expect(delta.count == 2)  // One site request + one bounded fallback header request.
            #expect(delta.filter { $0.contains("/sports/basketball/mens-college-basketball/scoreboard") }.count == 1)
            #expect(delta.filter { $0.contains("league=mens-college-basketball") }.count == 1)
            #expect(store.consecutiveLiveMisses(for: "401925879") == miss)
            #expect(store.game(id: "401925879") == seededGame)
            #expect(store.gamesRevision == 1)
        }
        #expect(store.staleLiveGameIDs.contains("401925879"))  // Update delayed treatment.

        let beforeRecovery = await loader.startedURLs.count
        await store.refreshLive()
        let recoveryDelta = Array((await loader.startedURLs).dropFirst(beforeRecovery))
        #expect(recoveryDelta.count == 1)  // Covered by the site response: no fallback.
        #expect(store.consecutiveLiveMisses(for: "401925879") == 0)
        #expect(!store.staleLiveGameIDs.contains("401925879"))
        #expect(store.game(id: "401925879")?.status.detail == "Q2 3:40")
        #expect(store.gamesRevision == 2)
        let row = store.lastFetchReport?.queries.first { $0.query.endpoint == .siteScoreboard }
        #expect(row?.matchedTargetCount == 1 && row?.missingTargetCount == 0)
    }

    /// #08: a cancelled poll discards its held site response entirely — no publication, no
    /// miss counted, no coverage reset (a seeded miss survives unchanged).
    @Test func cancelledNCAAMPollDiscardsWithoutMissOrReset() async throws {
        let kickoff = ncaamKickoff()
        let iso = ISO8601DateFormatter().string(from: kickoff)
        let game = ncaamGame(
            id: "401925879", startDate: kickoff, state: .live, shortDetail: "Q2", detail: "Q2 3:41",
            awayTeamID: "2250", awayName: "Gonzaga", awayScore: "38",
            homeTeamID: "26", homeName: "UCLA", homeScore: "41")
        let emptySite = Data(#"{"leagues":[{"slug":"mens-college-basketball"}],"events":[]}"#.utf8)
        let validPayload = ncaamSitePayload(events: [
            NCAAMEventSpec(id: "401925879", date: iso, awayTeamID: "2250", awayScore: "38", homeTeamID: "26", homeScore: "41", state: "in", shortDetail: "Q2", detail: "Q2 3:40")
        ])
        let loader = GatedScheduleLoader(payload: Baseline.emptyHeader)
        await loader.setRoute(matching: "/sports/basketball/mens-college-basketball/scoreboard", steps: [.ok(emptySite), .ok(validPayload)])
        await loader.setRoute(matching: "league=mens-college-basketball", steps: [.ok(Baseline.emptyHeader)])
        let store = ncaamStore(games: [game], loader: loader)
        defer { Task { await loader.releaseHeld(); await loader.stopHolding() } }

        await store.refreshLive()  // Completed miss: exactly one.
        #expect(store.consecutiveLiveMisses(for: "401925879") == 1)
        #expect(store.gamesRevision == 1)

        await loader.hold(matching: "/sports/basketball/mens-college-basketball/scoreboard")
        let poll = Task { await store.refreshLive() }
        try await loader.waitForStarted(matching: "/sports/basketball/mens-college-basketball/scoreboard", count: 2)
        poll.cancel()
        await loader.releaseHeld()
        await poll.value

        #expect(store.lastDiscardedPollReason == .cancelled)
        #expect(store.game(id: "401925879")?.status.detail == "Q2 3:41")
        #expect(store.gamesRevision == 1)
        #expect(store.consecutiveLiveMisses(for: "401925879") == 1)  // Neither a miss nor a reset.
    }

    /// #08 rollback through the real store: with men's college basketball removed from the
    /// eligible set the poll takes the original path exactly — the single header range request
    /// with `groups=50` — and no site-scoreboard URL is started.
    @Test func disablingEligibilityRestoresOriginalHeaderPollPathForNCAAM() async throws {
        let kickoff = ncaamKickoff()
        let game = ncaamGame(
            id: "401925879", startDate: kickoff, state: .live, shortDetail: "Q2", detail: "Q2 3:41",
            awayTeamID: "2250", awayName: "Gonzaga", awayScore: "38",
            homeTeamID: "26", homeName: "UCLA", homeScore: "41")
        let headerPayload = Baseline.header(
            sport: "basketball", slug: "mens-college-basketball", leagueName: "Men's College Basketball",
            abbreviation: "NCAAM", kickoff: kickoff, events: [
                Baseline.EventSpec(id: "401925879", awayName: "Gonzaga", awayTeamID: "2250", awayAbbreviation: "GONZ", homeName: "UCLA", homeTeamID: "26", homeAbbreviation: "UCLA", state: "in", shortDetail: "Q2 3:40", awayScore: "38", homeScore: "41")
            ])
        let loader = GatedScheduleLoader(payload: Baseline.emptyHeader)
        await loader.setRoute(matching: "league=mens-college-basketball", steps: [.ok(headerPayload)])
        let store = ncaamStore(games: [game], loader: loader, eligibleLeagues: [])

        await store.refreshLive()

        let expected = ScheduleRequestBuilder.urls(
            for: LeagueCatalog.pollQuery(sport: .basketball, leagueSlug: "mens-college-basketball"),
            now: Date(), calendar: .current).map(\.absoluteString)
        #expect(await loader.startedURLs == expected)
        #expect(!(await loader.startedURLs).contains { $0.contains("/sports/basketball/mens-college-basketball/scoreboard") })
        #expect(store.game(id: "401925879")?.status.detail == "Q2 3:40")
        #expect(store.consecutiveLiveMisses(for: "401925879") == 0)
        #expect(store.gamesRevision == 2)
    }

    // MARK: #09 mixed-league rollout poll through the real store

    private var nhlLeague: League {
        League(id: "hockey/nhl", sport: .hockey, slug: "nhl", name: "NHL", abbreviation: "NHL")
    }

    /// #09 core: in one mixed poll the NBA site request succeeds and publishes its clock-only
    /// update while the NHL site peer is still held (one slow/failing league cannot hold the
    /// others); the NHL site leg then fails (503, retried once by the existing retry policy),
    /// exactly one bounded fallback runs, returns no cover, and the cached NHL game is kept
    /// verbatim with exactly one coverage miss. Synthetic payloads only (no live traffic).
    @Test func nbaPublishesWhileNHLHeldThenNHLFallsBackOnceAndKeepsCached() async throws {
        // Reuses the #08 eastern-safe instant: at least 2h from both Eastern midnights (one
        // planned request on the Eastern slate) and inside every enabled sport's live ceiling
        // (basketball 5h is the tightest; hockey is 6h). NHL plans `.eastern` by sport default.
        let kickoff = ncaamKickoff()
        let iso = ISO8601DateFormatter().string(from: kickoff)
        let nhlPlan = ScheduleRequestPlanner.plan(
            targets: [
                ScheduleRequestPlanner.Target(eventID: "401904999", sport: .hockey, leagueSlug: "nhl", scheduledStart: kickoff)
            ],
            calendar: .current)
        #expect(nhlPlan.requests.count == 1)
        #expect(nhlPlan.requests.first?.url.absoluteString.contains("/sports/hockey/nhl/scoreboard?dates=") == true)

        let nba = Game(
            id: Baseline.nbaID, league: nbaLeague, startDate: kickoff,
            name: "Harbor City at Capital", shortName: "HAR @ CAP",
            status: GameStatus(state: .live, shortDetail: "Q2", detail: "Q2 5:00"),
            away: cachedCompetitor(leagueID: nbaLeague.id, teamID: "905", name: "Harbor City", score: "40", isHome: false),
            home: cachedCompetitor(leagueID: nbaLeague.id, teamID: "906", name: "Capital", score: "38", isHome: true),
            broadcasts: [])
        let nhl = Game(
            id: "401904999", league: nhlLeague, startDate: kickoff,
            name: "Away Hockey at Home Hockey", shortName: "AWY @ HOM",
            status: GameStatus(state: .live, shortDetail: "2nd Period", detail: "2nd Period"),
            away: cachedCompetitor(leagueID: nhlLeague.id, teamID: "21", name: "Away Hockey", score: "2", isHome: false),
            home: cachedCompetitor(leagueID: nhlLeague.id, teamID: "10", name: "Home Hockey", score: "1", isHome: true),
            broadcasts: [])
        let nbaSitePayload = ncaamSitePayload(events: [
            NCAAMEventSpec(id: Baseline.nbaID, date: iso, awayTeamID: "905", awayScore: "40", homeTeamID: "906", homeScore: "38", state: "in", shortDetail: "Q2", detail: "Q2 4:59"),
        ], slug: "nba")
        let loader = GatedScheduleLoader(payload: Baseline.emptyHeader)
        await loader.setRoute(matching: "/sports/basketball/nba/scoreboard", steps: [.ok(nbaSitePayload)])
        await loader.setRoute(matching: "/sports/hockey/nhl/scoreboard", steps: [.ok(Data(), status: 503)])
        await loader.setRoute(matching: "league=nhl", steps: [.ok(Baseline.emptyHeader)])
        let store = ncaamStore(games: [nba, nhl], loader: loader)
        #expect(store.gamesRevision == 1)
        await loader.hold(matching: "/sports/hockey/nhl/scoreboard")
        defer { Task { await loader.releaseHeld() } }  // Backstop only; the poll path stops holding below.

        let poll = Task { await store.refreshLive() }
        #expect(await waitForFirstDiagnosticEntry(store: store), "first diagnostic entry arrived; log: \(store.diagnosticLogEntries)")

        // NBA clock-only update already published (scores unchanged); held NHL peer untouched.
        #expect(store.game(id: Baseline.nbaID)?.status.detail == "Q2 4:59")
        #expect(store.game(id: Baseline.nbaID)?.away.score == "40" && store.game(id: Baseline.nbaID)?.home.score == "38")
        #expect(store.game(id: "401904999")?.status.detail == "2nd Period")
        #expect(store.game(id: "401904999")?.away.score == "2" && store.game(id: "401904999")?.home.score == "1")
        #expect(store.gamesRevision == 2)

        // Stop holding BEFORE releasing: the released 503 leg retries once (existing policy)
        // and that retry must pass the gate instead of being held again.
        await loader.stopHolding()
        await loader.releaseHeld()
        await poll.value

        // NHL site failed (503 + the one existing-policy retry), one bounded fallback ran and
        // returned no cover: cached NHL game kept verbatim, exactly one miss; NBA stays covered.
        #expect(store.game(id: "401904999") == nhl)
        #expect(store.consecutiveLiveMisses(for: "401904999") == 1)
        #expect(store.consecutiveLiveMisses(for: Baseline.nbaID) == 0)
        #expect(store.gamesRevision == 2)
        let urls = await loader.startedURLs
        #expect(urls.filter { $0.contains("/sports/basketball/nba/scoreboard") }.count == 1)
        #expect(urls.filter { $0.contains("/sports/hockey/nhl/scoreboard") }.count == 2)  // 503 + one retry.
        #expect(urls.filter { $0.contains("league=nhl") }.count == 1)  // Bounded fallback, exactly once.
        #expect(urls.count == 4)
    }

    // MARK: #10 soccer site-scoreboard rollout through the real store

    private var eng1League: League {
        League(id: "soccer/eng.1", sport: .soccer, slug: "eng.1", name: "Premier League", abbreviation: "EPL")
    }

    private func eng1Competitor(_ teamID: String, name: String, score: String, isHome: Bool) -> Competitor {
        Competitor(
            key: TeamKey(leagueID: eng1League.id, teamID: teamID),
            displayName: name, shortName: name, abbreviation: name,
            location: nil, colorHex: nil, alternateColorHex: nil,
            logoURL: nil, logoDarkURL: nil, score: score, isHome: isHome)
    }

    private func eng1Game(
        id: String, startDate: Date, state: GameState, detail: String,
        awayTeamID: String, awayName: String, awayScore: String,
        homeTeamID: String, homeName: String, homeScore: String,
        broadcasts: [Broadcast] = []
    ) -> Game {
        Game(
            id: id, league: eng1League, startDate: startDate,
            name: "\(awayName) at \(homeName)", shortName: "AWY @ HOM",
            status: GameStatus(state: state, shortDetail: detail, detail: detail),
            away: eng1Competitor(awayTeamID, name: awayName, score: awayScore, isHome: false),
            home: eng1Competitor(homeTeamID, name: homeName, score: homeScore, isHome: true),
            broadcasts: broadcasts)
    }

    /// Determinism pin (#10): at every probed instant the derived soccer kickoff is in the
    /// past, strictly inside soccer's 4h live ceiling, at least 2h from both UTC midnights,
    /// and plans exactly one `eng.1` site request — so the request-count pins below hold
    /// at any wall-clock time, including around UTC midnight.
    @Test func soccerKickoffStaysSingleRequestInsideSoccerCeilingAtUTCBoundaries() {
        var utcCalendar = Calendar(identifier: .gregorian)
        utcCalendar.timeZone = TimeZone(identifier: "UTC")!
        let base = utcCalendar.date(from: DateComponents(year: 2026, month: 11, day: 17))!
        for step in stride(from: 600.0, through: 26 * 3600, by: 1800) {
            let now = base.addingTimeInterval(step)
            let kickoff = Baseline.soccerKickoff(now: now)
            #expect(kickoff <= now, "kickoff in past at +\(step)s")
            #expect(now.timeIntervalSince(kickoff) < 4 * 3600, "strict soccer ceiling at +\(step)s")
            let dayStart = utcCalendar.startOfDay(for: kickoff)
            let nextDayStart = dayStart.addingTimeInterval(24 * 3600)
            #expect(kickoff.timeIntervalSince(dayStart) >= 2 * 3600, "at least 2h after UTC midnight at +\(step)s")
            #expect(nextDayStart.timeIntervalSince(kickoff) >= 2 * 3600, "at least 2h before next UTC midnight at +\(step)s")
            let plan = ScheduleRequestPlanner.plan(
                targets: [
                    ScheduleRequestPlanner.Target(eventID: "401932185", sport: .soccer, leagueSlug: "eng.1", scheduledStart: kickoff)
                ],
                calendar: .current)
            #expect(plan.requests.count == 1, "single site request at +\(step)s")
        }
    }

    /// #10 core (Bradford pattern): cached live 39' 0-2; a targeted site FT 0-5 publishes
    /// while a broad full discovery is still held (hockey leg), with both games of the
    /// competition/date covered by ONE deduped site request and cached broadcasts intact.
    /// The held discovery then completes carrying the stale 39' copy, and a later poll
    /// delivers another stale live site copy — the accepted final is terminal both times:
    /// no revived live badge, no Featured (live) priority.
    @Test func bradfordSiteFTPublishesWhileDiscoveryHeldThenStaleLiveCopiesCannotRevive() async throws {
        let kickoff = Baseline.soccerKickoff()
        let broadcasts = [Broadcast(name: "Sky Sports", shortName: "SKY", callLetters: nil, slug: "sky", medium: .tv, isNational: false, priority: 1)]
        let bradford = eng1Game(
            id: Baseline.bradfordID, startDate: kickoff, state: .live, detail: "39'",
            awayTeamID: "902", awayName: "Manchester City", awayScore: "2",
            homeTeamID: "901", homeName: "Bradford", homeScore: "0", broadcasts: broadcasts)
        let second = eng1Game(
            id: Baseline.secondID, startDate: kickoff, state: .live, detail: "39'",
            awayTeamID: "903", awayName: "Eastvale", awayScore: "1",
            homeTeamID: "904", homeName: "Westport", homeScore: "1")
        let siteFT = Baseline.soccerSitePayload(kickoff: kickoff, events: [
            Baseline.bradford(state: "post", minute: "FT", awayScore: "5"),
            Baseline.secondSoccer(minute: "40'"),
        ])
        let siteStaleLive = Baseline.soccerSitePayload(kickoff: kickoff, events: [
            Baseline.bradford(minute: "39'"),
            Baseline.secondSoccer(),
        ])
        let loader = GatedScheduleLoader(payload: Baseline.emptyHeader)
        await Baseline.installCollegeFootballRoute(on: loader)
        await loader.setRoute(matching: Baseline.soccerSiteLeague, steps: [.ok(siteFT), .ok(siteStaleLive)])
        await loader.setRoute(matching: Baseline.soccerDiscovery, steps: [.ok(Baseline.soccerPayload(
            kickoff: kickoff, bradford: Baseline.bradford(), second: Baseline.secondSoccer()))])
        let clock = ManualPlaybackClock()
        let store = ScheduleStore(
            previewGames: [bradford, second],
            client: ESPNScheduleClient(loader: loader, sleep: { _ in }),
            sleep: { try await clock.sleep($0) }, elapsed: { clock.now })
        #expect(store.gamesRevision == 1)
        await loader.hold(matching: Baseline.hockeyDiscovery)
        defer { Task { await loader.stopHolding(); await loader.releaseHeld() } }

        // Broad discovery starts and is held on its hockey leg; the poll runs underneath it.
        let full = Task { await store.refresh() }
        try await loader.waitForStarted(matching: Baseline.hockeyDiscovery, count: 1)
        await store.refreshLive()

        let published = store.game(id: Baseline.bradfordID)
        #expect(Baseline.scoreLine(published) == "FT 0–5 final")
        #expect(published?.home.key.teamID == "901" && published?.away.key.teamID == "902")
        #expect(published?.home.displayName == "Bradford" && published?.away.displayName == "Manchester City")
        #expect(published?.broadcasts == broadcasts)
        #expect(Baseline.scoreLine(store.game(id: Baseline.secondID)) == "40' 1–1 live")
        #expect(!Baseline.feed(store: store, now: Date()).featured.map(\.id).contains(Baseline.bradfordID))
        #expect(store.consecutiveLiveMisses(for: Baseline.bradfordID) == 0)
        #expect(store.gamesRevision == 2)
        let plan = ScheduleRequestPlanner.plan(
            targets: [
                ScheduleRequestPlanner.Target(eventID: Baseline.bradfordID, sport: .soccer, leagueSlug: "eng.1", scheduledStart: kickoff),
                ScheduleRequestPlanner.Target(eventID: Baseline.secondID, sport: .soccer, leagueSlug: "eng.1", scheduledStart: kickoff),
            ],
            calendar: .current)
        #expect(plan.requests.count == 1)
        let siteURLsSoFar = (await loader.startedURLs).filter { $0.contains(Baseline.soccerSiteLeague) }
        #expect(siteURLsSoFar == [plan.requests[0].url.absoluteString])
        #expect(!(await loader.startedURLs).contains { $0.contains("league=eng.1") })  // Covered: no fallback.

        // The held broad discovery completes with the stale live copy: final stays terminal.
        await loader.stopHolding()
        await loader.releaseHeld()
        await full.value
        #expect(Baseline.scoreLine(store.game(id: Baseline.bradfordID)) == "FT 0–5 final")
        #expect(!Baseline.feed(store: store, now: Date()).featured.map(\.id).contains(Baseline.bradfordID))

        // A later poll delivers a stale live site copy: still terminal, teams unchanged.
        await store.refreshLive()
        let revived = store.game(id: Baseline.bradfordID)
        #expect(revived?.status.state == .final && revived?.status.detail == "FT")
        #expect(revived?.home.score == "0" && revived?.away.score == "5")
        #expect(revived?.broadcasts == broadcasts)
    }

    /// #10 Colombia pattern at the store seam (synthetic teams): discovery/league halftime
    /// vs site 86' at the same score — clock-only advance publishes through the site
    /// scoreboard with no fallback request; a stoppage-time clock then adopts as opaque
    /// display and the game stays live (FT never inferred).
    @Test func soccerClockOnlyAndStoppageAdvancePublishThroughSiteWithoutFallback() async throws {
        let kickoff = Baseline.soccerKickoff()
        let cached = eng1Game(
            id: "7041", startDate: kickoff, state: .live, detail: "45'",
            awayTeamID: "11", awayName: "Away Club", awayScore: "1",
            homeTeamID: "22", homeName: "Home Club", homeScore: "1")
        func spec(_ detail: String) -> Baseline.EventSpec {
            Baseline.EventSpec(
                id: "7041", awayName: "Away Club", awayTeamID: "11", awayAbbreviation: "AWY",
                homeName: "Home Club", homeTeamID: "22", homeAbbreviation: "HOM",
                state: "in", shortDetail: detail, awayScore: "1", homeScore: "1")
        }
        let loader = GatedScheduleLoader(payload: Baseline.emptyHeader)
        await loader.setRoute(matching: Baseline.soccerSiteLeague, steps: [
            .ok(Baseline.soccerSitePayload(kickoff: kickoff, events: [spec("86'")])),
            .ok(Baseline.soccerSitePayload(kickoff: kickoff, events: [spec("90+3'")])),
        ])
        await loader.setRoute(matching: "league=eng.1", steps: [.ok(Baseline.emptyHeader)])
        let clock = ManualPlaybackClock()
        let store = ScheduleStore(
            previewGames: [cached],
            client: ESPNScheduleClient(loader: loader, sleep: { _ in }),
            sleep: { try await clock.sleep($0) }, elapsed: { clock.now })

        await store.refreshLive()
        #expect(store.game(id: "7041")?.status.detail == "86'")
        #expect(store.game(id: "7041")?.away.score == "1" && store.game(id: "7041")?.home.score == "1")
        #expect(store.gamesRevision == 2)
        #expect(store.consecutiveLiveMisses(for: "7041") == 0)

        await store.refreshLive()
        #expect(store.game(id: "7041")?.status.state == .live)
        #expect(store.game(id: "7041")?.status.detail == "90+3'")
        #expect(store.gamesRevision == 3)

        let urls = await loader.startedURLs
        #expect(urls.filter { $0.contains(Baseline.soccerSiteLeague) }.count == 2)
        #expect(!urls.contains { $0.contains("league=eng.1") })  // Covered both polls: no fallback.
    }

    /// #10 multiple competitions in one poll: the `eng.1` site leg publishes its FT update
    /// while the NBA site peer is still held; releasing the peer then publishes its own
    /// clock-only update. One slow league cannot hold the other (mirrors the #09 pin).
    @Test func eng1PublishesWhileNBAPeerIsHeldInSamePoll() async throws {
        let soccerKickoff = Baseline.soccerKickoff()
        let nbaKickoff = Baseline.easternSafeKickoff()
        let bradford = eng1Game(
            id: Baseline.bradfordID, startDate: soccerKickoff, state: .live, detail: "39'",
            awayTeamID: "902", awayName: "Manchester City", awayScore: "2",
            homeTeamID: "901", homeName: "Bradford", homeScore: "0")
        let nba = Game(
            id: Baseline.nbaID, league: nbaLeague, startDate: nbaKickoff,
            name: "Harbor City at Capital", shortName: "HAR @ CAP",
            status: GameStatus(state: .live, shortDetail: "Q2", detail: "Q2 5:00"),
            away: cachedCompetitor(leagueID: nbaLeague.id, teamID: "905", name: "Harbor City", score: "40", isHome: false),
            home: cachedCompetitor(leagueID: nbaLeague.id, teamID: "906", name: "Capital", score: "38", isHome: true),
            broadcasts: [])
        let loader = GatedScheduleLoader(payload: Baseline.emptyHeader)
        await loader.setRoute(matching: Baseline.soccerSiteLeague, steps: [.ok(Baseline.soccerSitePayload(
            kickoff: soccerKickoff,
            events: [Baseline.bradford(state: "post", minute: "FT", awayScore: "5")]))])
        await loader.setRoute(matching: Baseline.nbaSiteLeague, steps: [.ok(Baseline.nbaSitePayload(
            kickoff: nbaKickoff, game: Baseline.nba(detail: "Q2 4:59")))])
        let store = ncaamStore(games: [bradford, nba], loader: loader)
        #expect(store.gamesRevision == 1)
        await loader.hold(matching: Baseline.nbaSiteLeague)
        defer { Task { await loader.releaseHeld() } }

        let poll = Task { await store.refreshLive() }
        #expect(await waitForFirstDiagnosticEntry(store: store), "first diagnostic entry arrived; log: \(store.diagnosticLogEntries)")
        #expect(Baseline.scoreLine(store.game(id: Baseline.bradfordID)) == "FT 0–5 final")
        #expect(store.game(id: Baseline.nbaID)?.status.detail == "Q2 5:00")  // Held peer untouched.
        #expect(store.gamesRevision == 2)

        await loader.stopHolding()
        await loader.releaseHeld()
        await poll.value
        #expect(store.game(id: Baseline.nbaID)?.status.detail == "Q2 4:59")
        #expect(store.game(id: Baseline.nbaID)?.away.score == "40" && store.game(id: Baseline.nbaID)?.home.score == "38")
        #expect(store.gamesRevision == 3)
        let urls = await loader.startedURLs
        #expect(urls.filter { $0.contains(Baseline.soccerSiteLeague) }.count == 1)
        #expect(urls.filter { $0.contains(Baseline.nbaSiteLeague) }.count == 1)
        #expect(!urls.contains { $0.contains("league=eng.1") || $0.contains("league=nba") })
    }
}
