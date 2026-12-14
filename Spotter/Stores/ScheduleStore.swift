import Foundation
import Observation
import SwiftUI
import ESPNClient
import SpotterFeed
import SpotterModels
import Storage

@MainActor @Observable
final class ScheduleStore {
    private(set) var games: [Game] = []
    /// Advances once per accepted publication that changes `games` (scores and clocks included), never for a failed,
    /// cancelled or identical one. Lets Search compare one integer instead of the whole array.
    private(set) var gamesRevision = 0
    private(set) var lastFullFetch: Date?
    private(set) var isRefreshing = false
    /// True once `start()` has read the cached snapshot (before the network refresh).
    private(set) var hasLoaded = false
    @ObservationIgnored private var fullRefreshGeneration = 0
    /// The last completed full refresh or live poll, including failed and empty-game results. Memory only; never part
    /// of the saved snapshot.
    private(set) var lastFetchReport: ScheduleFetchReport?
    /// Allocated before every fetch; only the newest-started, non-cancelled fetch may publish a report.
    @ObservationIgnored private var diagnosticsGeneration = 0
    private(set) var refreshProblem: String?
    /// Memory-only; always off at launch. Never persisted (not in Preferences).
    private(set) var verboseRequestLogging = false
    @ObservationIgnored private var diagnosticLog = ScheduleDiagnosticLog(capacity: 200)
    /// Observed counter that advances whenever the ring's visible content changes.
    private var diagnosticLogRevision = 0

    /// Why the most recent live poll's results were discarded instead of published.
    enum DiscardedPollReason: Equatable, Sendable {
        case cancelled
        case supersededByFullRefresh
    }

    /// Memory-only consequence of the last discarded poll; nil when nothing was discarded yet.
    private(set) var lastDiscardedPollReason: DiscardedPollReason?

    /// Consecutive completed live-poll misses per game ID, and whether an accepted result ever covered it.
    /// Cached live rows start unverified (no entry); only accepted matching results verify/reset.
    struct LiveCoverage: Equatable, Sendable {
        var consecutiveMisses = 0
        var verified = false
    }

    /// Per-game live coverage. Internal (not private) so hosted tests can assert the traced scenario.
    @ObservationIgnored var liveCoverageByGameID: [String: LiveCoverage] = [:]

    /// Games stale enough to lose live presentation: at least three consecutive completed poll misses during
    /// active demand while still within their sport's live-validity ceiling. Memory only; persisted status
    /// and scores are never rewritten.
    private(set) var staleLiveGameIDs: Set<String> = []

    func consecutiveLiveMisses(for id: String) -> Int {
        liveCoverageByGameID[id]?.consecutiveMisses ?? 0
    }

    @ObservationIgnored private let client: ESPNScheduleClient
    @ObservationIgnored private let cache: JSONFileStore<ScheduleSnapshot>
    @ObservationIgnored private var pollTask: Task<Void, Never>?
    @ObservationIgnored private var kickTask: Task<Void, Never>?
    /// Screens/players currently showing live content. The poll loop runs while this is non-empty.
    @ObservationIgnored private var liveOwners: Set<UUID> = []
    @ObservationIgnored private let sleep: @MainActor (Duration) async throws -> Void
    /// Monotonic clock for poll start deadlines (injected in tests; never wall time).
    @ObservationIgnored private let elapsed: @MainActor () -> Duration

    /// Live-poll fencing/coalescing state. One poll at a time; demand arriving while a full refresh or a poll
    /// is in flight is remembered (`pendingLiveDemand`) and reevaluated when the in-flight fetch finishes.
    @ObservationIgnored private var isLivePolling = false
    @ObservationIgnored private var pendingLiveDemand = false
    @ObservationIgnored private var pollEpoch = 0
    @ObservationIgnored private var lastCoveringAttemptStartedAt: Duration?
    @ObservationIgnored private var activePoll: PollContext?
    @ObservationIgnored private var activePollAccumulatedIDs: Set<String> = []
    @ObservationIgnored private var activePollQueryIDs: [LeagueQuery: Set<String>] = [:]
    @ObservationIgnored private var activePollPublishedAt: [LeagueQuery: Date] = [:]

    private struct PollContext {
        let id: UUID
        let epoch: Int
        let fullGeneration: Int
        let diagnosticsGeneration: Int
        let targetsByQuery: [LeagueQuery: [String]]
        let startedRevision: Int
    }

    init(
        client: ESPNScheduleClient = ESPNScheduleClient(),
        cache: JSONFileStore<ScheduleSnapshot> = JSONFileStore(fileURL: StorageLocation.scheduleCacheFile),
        sleep: @escaping @MainActor (Duration) async throws -> Void = { try await Task.sleep(for: $0) },
        elapsed: @escaping @MainActor () -> Duration = { .seconds(ProcessInfo.processInfo.systemUptime) }
    ) {
        self.client = client
        self.cache = cache
        self.sleep = sleep
        self.elapsed = elapsed
    }

    /// Demo only: the clock the Games feed is built at. Nil in production (always the real clock); set solely by the
    /// DEBUG preview initializer, so the demo feed cannot change with the time of day.
    @ObservationIgnored private(set) var pinnedFeedNow: Date?

    /// The instant a Games screen builds its feed at: the demo's pinned clock, otherwise `real`.
    func feedNow(_ real: Date) -> Date { pinnedFeedNow ?? real }

    #if DEBUG
    /// Preview/test seeding: in-memory games, cache pointed at a throwaway file.
    convenience init(
        previewGames: [Game],
        feedNow: Date? = nil,
        client: ESPNScheduleClient = ESPNScheduleClient(loader: OfflineScheduleLoader()),
        sleep: @escaping @MainActor (Duration) async throws -> Void = { try await Task.sleep(for: $0) },
        elapsed: @escaping @MainActor () -> Duration = { .seconds(ProcessInfo.processInfo.systemUptime) }
    ) {
        self.init(
            client: client,
            cache: JSONFileStore(fileURL: URL.temporaryDirectory.appending(path: "spotter-preview-schedule-\(UUID().uuidString).json")),
            sleep: sleep, elapsed: elapsed)
        publishGames(previewGames)
        pinnedFeedNow = feedNow
        lastFullFetch = .now
    }
    #endif

    isolated deinit {
        pollTask?.cancel()
        kickTask?.cancel()
    }

    /// The single write path for `games`; the array comparison happens here, once per publication.
    private func publishGames(_ new: [Game]) {
        guard new != games else { return }
        games = new
        gamesRevision += 1
    }

    func start() async {
        if let snapshot = try? await cache.load() {
            publishGames(snapshot.games)
            lastFullFetch = snapshot.fetchedAt
        }
        hasLoaded = true
        await refresh()
    }

    func refresh() async {
        guard !isRefreshing else { return }
        isRefreshing = true
        lastCoveringAttemptStartedAt = elapsed()
        defer {
            isRefreshing = false
            // A full fetch intervened while live demand wanted a poll: reevaluate it now (due-gated inside).
            if pendingLiveDemand {
                pendingLiveDemand = false
                kickLivePollIfDue()
            }
        }

        let now = Date()
        diagnosticsGeneration += 1
        let diagnostics = diagnosticsGeneration
        let result = await client.fetch(
            LeagueCatalog.defaultQueries, now: now, calendar: .current,
            onDiagnostic: diagnosticSink(generation: diagnostics), kind: .full)
        // A cancelled (possibly partial) fetch must publish nothing.
        guard !Task.isCancelled else { return }
        publishReport(enrichedFullReport(result.report), generation: diagnostics)

        let outcome = ScheduleRefreshOutcome.apply(result: result, cached: games, lastFullFetch: lastFullFetch, now: now)
        refreshProblem = outcome.problem
        guard !result.isCompleteFailure else { return }

        publishGames(outcome.games)
        reconcileCoverageAfterPublish(outcome.games, freshIDs: Set(result.games.map(\.id)))
        lastFullFetch = outcome.lastFullFetch
        fullRefreshGeneration += 1
        await saveSnapshot()
    }

    /// One targeted live poll. Direct callers (tests, the loop after its due check, the kick) get a forced
    /// attempt; the loop and kick enforce the 30 s monotonic cadence before calling.
    func refreshLive() async {
        guard let context = beginLivePoll() else { return }
        defer { finishPoll(context) }

        let ordered = context.targetsByQuery.keys.sorted { Self.sortKey($0) < Self.sortKey($1) }
        let result = await client.fetch(
            ordered, now: Date(), calendar: .current,
            onDiagnostic: diagnosticSink(generation: context.diagnosticsGeneration),
            onQueryResult: pollResultSink(contextID: context.id), kind: .poll)
        guard pollFenceIsCurrent(context) else {
            lastDiscardedPollReason =
                (Task.isCancelled || context.epoch != pollEpoch) ? .cancelled : .supersededByFullRefresh
            return
        }
        let polledIDs = activePollAccumulatedIDs.union(result.games.map(\.id))
        publishReport(
            enrichedPollReport(result.report, context: context, polledIDs: polledIDs),
            generation: context.diagnosticsGeneration)
        evaluatePollCoverage(context, report: result.report, polledIDs: polledIDs)
        // Batch publish kept for exactness (a fallback leg completing after its poll query); identical
        // results are a no-op in `publishGames`, revision included.
        if !result.games.isEmpty {
            publishGames(ScheduleMerge.mergingPoll(cached: games, polled: result.games))
            reconcileCoverageAfterPublish(games, freshIDs: Set(result.games.map(\.id)))
        }
        // At most one snapshot save per completed poll, however many queries published incrementally.
        if gamesRevision != context.startedRevision {
            await saveSnapshot()
        }
    }

    /// Synchronous check-and-set (MainActor-serialized): marks the poll in flight and records its covering
    /// attempt start. Returns nil when a poll/full refresh is already running or no game needs polling.
    private func beginLivePoll() -> PollContext? {
        guard !isLivePolling else { return nil }
        if isRefreshing {
            pendingLiveDemand = true
            return nil
        }
        let now = Date()
        let pollGames = Self.pollTargetGames(in: games, now: now)
        guard !pollGames.isEmpty else { return nil }

        var targetsByQuery: [LeagueQuery: [String]] = [:]
        for game in pollGames {
            targetsByQuery[LeagueCatalog.pollQuery(for: game.league), default: []].append(game.id)
        }
        isLivePolling = true
        pendingLiveDemand = false
        lastCoveringAttemptStartedAt = elapsed()
        diagnosticsGeneration += 1
        let context = PollContext(
            id: UUID(), epoch: pollEpoch, fullGeneration: fullRefreshGeneration,
            diagnosticsGeneration: diagnosticsGeneration, targetsByQuery: targetsByQuery,
            startedRevision: gamesRevision)
        activePoll = context
        activePollAccumulatedIDs = []
        activePollQueryIDs = [:]
        activePollPublishedAt = [:]
        return context
    }

    private func finishPoll(_ context: PollContext) {
        if activePoll?.id == context.id {
            activePoll = nil
            activePollAccumulatedIDs = []
            activePollQueryIDs = [:]
            activePollPublishedAt = [:]
        }
        isLivePolling = false
        if pendingLiveDemand {
            pendingLiveDemand = false
        }
        // If this poll itself ran past the interval, its successor is already due: start it now instead of
        // waiting for the loop's chunk sleep. Due-gating inside keeps normal cadence untouched.
        kickLivePollIfDue()
    }

    private func pollFenceIsCurrent(_ context: PollContext) -> Bool {
        activePoll?.id == context.id && context.epoch == pollEpoch
            && context.fullGeneration == fullRefreshGeneration && !Task.isCancelled
    }

    private func pollResultSink(contextID: UUID) -> @Sendable (LeagueQuery, [Game]) async -> Void {
        { [weak self] query, games in await self?.publishPolledQuery(query, games: games, contextID: contextID) }
    }

    /// Incremental publication of one completed poll query while slower queries remain in flight.
    /// Fenced by poll identity, epoch (last-owner cancellation) and full-refresh generation; a late or
    /// superseded delivery changes nothing.
    private func publishPolledQuery(_ query: LeagueQuery, games: [Game], contextID: UUID) {
        guard let context = activePoll, context.id == contextID,
            context.epoch == pollEpoch, context.fullGeneration == fullRefreshGeneration, !Task.isCancelled
        else { return }
        activePollPublishedAt[query] = Date()
        for game in games {
            activePollAccumulatedIDs.insert(game.id)
            activePollQueryIDs[query, default: []].insert(game.id)
        }
        // An accepted result for a target resets its misses immediately, final or unchanged score included.
        if let targets = context.targetsByQuery[query] {
            for id in targets where activePollQueryIDs[query]?.contains(id) == true {
                liveCoverageByGameID[id] = LiveCoverage(consecutiveMisses: 0, verified: true)
            }
        }
        guard !games.isEmpty else { return }
        publishGames(ScheduleMerge.mergingPoll(cached: self.games, polled: games))
        reconcileCoverageAfterPublish(self.games, freshIDs: Set(games.map(\.id)))
    }

    /// Poll-end coverage: matched targets were already reset (incrementally and here for fallback legs);
    /// every other target of a completed poll takes one miss — missing when any leg succeeded, failed when
    /// none did (the per-query split is recorded in diagnostics). Discarded polls never reach here.
    private func evaluatePollCoverage(_ context: PollContext, report: ScheduleFetchReport?, polledIDs: Set<String>) {
        for targets in context.targetsByQuery.values {
            for id in targets where polledIDs.contains(id) {
                liveCoverageByGameID[id] = LiveCoverage(consecutiveMisses: 0, verified: true)
            }
        }
        for targets in context.targetsByQuery.values {
            for id in targets where !polledIDs.contains(id) {
                var coverage = liveCoverageByGameID[id] ?? LiveCoverage()
                coverage.consecutiveMisses += 1
                liveCoverageByGameID[id] = coverage
            }
        }
        _ = report
        refreshStaleLiveGameIDs()
    }

    /// Accepted fresh copies verify their games; a final clears stale treatment immediately; coverage for
    /// games no longer stored is pruned. Persisted games themselves are never rewritten here.
    private func reconcileCoverageAfterPublish(_ published: [Game], freshIDs: Set<String>) {
        for game in published where freshIDs.contains(game.id) {
            if liveCoverageByGameID[game.id] != nil || game.status.state == .live || game.status.state == .final {
                liveCoverageByGameID[game.id] = LiveCoverage(consecutiveMisses: 0, verified: true)
            }
        }
        let present = Set(published.map(\.id))
        liveCoverageByGameID = liveCoverageByGameID.filter { present.contains($0.key) }
        refreshStaleLiveGameIDs()
    }

    private func refreshStaleLiveGameIDs() {
        let now = Date()
        var byID: [String: Game] = [:]
        for game in games where byID[game.id] == nil { byID[game.id] = game }
        staleLiveGameIDs = Set(
            liveCoverageByGameID.compactMap { id, coverage in
                guard coverage.consecutiveMisses >= 3, let game = byID[id], game.isLive(at: now) else { return nil }
                return id
            })
    }

    /// Newest first, at most 200. Summaries always; request attempts/retries only while verbose logging is on.
    var diagnosticLogEntries: [ScheduleDiagnosticLogEntry] {
        _ = diagnosticLogRevision
        return diagnosticLog.entriesNewestFirst
    }

    /// Turning on affects future events only (no replay, no fetch). Turning off immediately removes request details
    /// while summaries and the last report stay.
    func setVerboseRequestLogging(_ enabled: Bool) {
        guard enabled != verboseRequestLogging else { return }
        verboseRequestLogging = enabled
        if !enabled {
            diagnosticLog.removeRequestDetails()
            diagnosticLogRevision += 1
        }
    }

    /// Sink for the client's live events. Accepts only the newest-started, non-cancelled fetch's events.
    /// Poll query summaries are enriched with that query's target counts and publication time.
    private func recordDiagnostic(_ event: ScheduleFetchEvent, generation: Int) {
        guard generation == diagnosticsGeneration, !Task.isCancelled else { return }
        var event = event
        if case .queryFinished(let diagnostic) = event, let context = activePoll,
            let targets = context.targetsByQuery[diagnostic.query]
        {
            let matched = targets.filter { activePollAccumulatedIDs.contains($0) }.count
            let unmatched = targets.count - matched
            let succeeded = diagnostic.hasSuccessfulLeg
            event = .queryFinished(
                diagnostic.enriched(
                    matched: matched, missing: succeeded ? unmatched : 0, failed: succeeded ? 0 : unmatched,
                    publishedAt: activePollPublishedAt[diagnostic.query]))
        }
        if case .queryFinished = event {} else if !verboseRequestLogging { return }
        diagnosticLog.append(event)
        diagnosticLogRevision += 1
    }

    private func diagnosticSink(generation: Int) -> @Sendable (ScheduleFetchEvent) async -> Void {
        { [weak self] event in await self?.recordDiagnostic(event, generation: generation) }
    }

    #if DEBUG
    func seedDiagnosticsForPreview(report: ScheduleFetchReport?, events: [ScheduleFetchEvent], verbose: Bool = true) {
        lastFetchReport = report
        verboseRequestLogging = verbose
        for event in events { diagnosticLog.append(event) }
        diagnosticLogRevision += 1
    }
    #endif

    private func publishReport(_ report: ScheduleFetchReport?, generation: Int) {
        guard generation == diagnosticsGeneration, let report, report != lastFetchReport else { return }
        lastFetchReport = report
    }

    private func enrichedFullReport(_ report: ScheduleFetchReport?) -> ScheduleFetchReport? {
        guard let report else { return nil }
        let publishedAt = Date()
        return report.enriched(
            publishedAt: publishedAt,
            diagnostics: report.queries.map { $0.enriched(matched: 0, missing: 0, failed: 0, publishedAt: publishedAt) })
    }

    private func enrichedPollReport(
        _ report: ScheduleFetchReport?, context: PollContext, polledIDs: Set<String>
    ) -> ScheduleFetchReport? {
        guard let report else { return nil }
        let diagnostics = report.queries.map { diagnostic -> ScheduleQueryDiagnostic in
            guard let targets = context.targetsByQuery[diagnostic.query] else {
                return diagnostic.enriched(
                    matched: diagnostic.matchedTargetCount, missing: diagnostic.missingTargetCount,
                    failed: diagnostic.failedTargetCount, publishedAt: activePollPublishedAt[diagnostic.query])
            }
            let matched = targets.filter { polledIDs.contains($0) }.count
            let unmatched = targets.count - matched
            let fallbackSucceeded = report.queries.contains {
                $0.query.endpoint == .personalized && $0.query.sport == diagnostic.query.sport && $0.hasSuccessfulLeg
            }
            let succeeded = diagnostic.hasSuccessfulLeg || fallbackSucceeded
            return diagnostic.enriched(
                matched: matched, missing: succeeded ? unmatched : 0, failed: succeeded ? 0 : unmatched,
                publishedAt: activePollPublishedAt[diagnostic.query])
        }
        return report.enriched(publishedAt: Date(), diagnostics: diagnostics)
    }

    func handleScenePhase(_ phase: ScenePhase) async {
        guard phase == .active else { return }
        if RefreshPolicy.shouldRefreshOnForeground(lastFetch: lastFullFetch, now: Date()) {
            await refresh()
        } else {
            kickLivePollIfDue()
        }
    }

    /// Registers or removes one owner's demand for live score polling. The 30 s loop starts when the first owner
    /// appears and stops when the last leaves; repeating an owner's state never restarts the loop's deadline, and
    /// an owner can only remove its own demand. The first eligible lease (and a foreground return while leased)
    /// requests a targeted poll immediately if due, coalesced with any startup/full refresh in flight.
    func setLiveContentVisible(_ visible: Bool, owner: UUID) {
        let wasEmpty = liveOwners.isEmpty
        if visible { liveOwners.insert(owner) } else { liveOwners.remove(owner) }
        if wasEmpty, !liveOwners.isEmpty {
            startPolling()
            kickLivePollIfDue()
        } else if !wasEmpty, liveOwners.isEmpty {
            pollTask?.cancel()
            pollTask = nil
            kickTask?.cancel()
            kickTask = nil
            pollEpoch += 1
            pendingLiveDemand = false
        }
    }

    /// Immediate poll request when due (no covering attempt started within the last 30 s); never overlaps a
    /// poll or a full refresh — in those cases demand is remembered and reevaluated on completion.
    private func kickLivePollIfDue() {
        guard !liveOwners.isEmpty else { return }
        if isRefreshing {
            pendingLiveDemand = true
            return
        }
        guard !isLivePolling,
            RefreshPolicy.isPollDue(lastStartedAt: lastCoveringAttemptStartedAt, now: elapsed())
        else { return }
        kickTask = Task { [weak self] in await self?.refreshLive() }
    }

    private func startPolling() {
        guard let interval = RefreshPolicy.pollInterval(liveContentVisible: true) else { return }
        pollTask?.cancel()
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self, !self.liveOwners.isEmpty else { return }
                // Monotonic 30 s start deadlines: wait out the remainder after the last covering attempt,
                // skip missed ticks (one poll when due, never a catch-up burst), never overlap fetches.
                if self.isLivePolling || self.isRefreshing {
                    do { try await self.sleep(interval) } catch { return }
                    continue
                }
                let now = self.elapsed()
                if !RefreshPolicy.isPollDue(lastStartedAt: self.lastCoveringAttemptStartedAt, now: now) {
                    do {
                        try await self.sleep(
                            RefreshPolicy.pollSleepDuration(lastStartedAt: self.lastCoveringAttemptStartedAt, now: now))
                    } catch { return }
                    continue
                }
                let coveringBefore = self.lastCoveringAttemptStartedAt
                await self.refreshLive()
                guard !Task.isCancelled else { return }
                if self.lastCoveringAttemptStartedAt == coveringBefore {
                    // Nothing was eligible to poll; reevaluate on the regular cadence instead of spinning.
                    do { try await self.sleep(interval) } catch { return }
                }
            }
        }
    }

    func game(id: String) -> Game? {
        games.first { $0.id == id }
    }

    /// Games worth a live poll at `now`: believed live (`isLive(at:)`), or scheduled to start within
    /// 15 minutes (or up to 6 h ago, not yet reported live). Pure, so hosted tests pass an explicit `now`.
    nonisolated static func pollTargetGames(in games: [Game], now: Date) -> [Game] {
        let soon = now.addingTimeInterval(15 * 60)
        let stale = now.addingTimeInterval(-6 * 3600)
        return games.filter { game in
            switch game.status.state {
            case .live where game.isLive(at: now): true
            case .scheduled where game.startDate <= soon && game.startDate >= stale: true
            default: false
            }
        }
    }

    /// Leagues worth a live poll at `now` (the same rule as `pollTargetGames`).
    nonisolated static func pollLeagues(in games: [Game], now: Date) -> [League] {
        pollTargetGames(in: games, now: now).map(\.league)
    }

    /// Whether any of `games` is worth a live poll at `now` (the same rule as `pollLeagues`).
    nonisolated static func needsPolling(in games: [Game], now: Date) -> Bool {
        !pollLeagues(in: games, now: now).isEmpty
    }

    private static func sortKey(_ query: LeagueQuery) -> String {
        "\(query.sport.rawValue)/\(query.leagueSlug ?? "")"
    }

    private func saveSnapshot() async {
        guard let lastFullFetch else { return }
        try? await cache.save(ScheduleSnapshot(fetchedAt: lastFullFetch, games: games))
    }
}
