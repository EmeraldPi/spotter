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
    /// Monotonic request counter, incremented when a fetch (full or poll) starts. Memory only.
    /// Freshness between overlapping fetches is ordered by this generation, never by completion
    /// order: play accepted from a fetch that started after a discovery fetch began survives that
    /// discovery when it finally returns (#05).
    @ObservationIgnored private var requestGeneration = 0
    /// Generation of the most recently published full discovery; a poll that started earlier is
    /// superseded by it, a poll that started later may still publish over it.
    @ObservationIgnored private var newestPublishedFullGeneration = 0
    /// The last completed full refresh or live poll, including failed and empty-game results. Memory only; never part
    /// of the saved snapshot.
    private(set) var lastFetchReport: ScheduleFetchReport? {
        didSet {
            switch lastFetchReport?.kind {
            case .full: lastFullReport = lastFetchReport
            case .poll: lastPollReport = lastFetchReport
            case nil: break
            }
        }
    }
    /// The last report of each kind, so a live poll never hides the full refresh in Diagnostics.
    private(set) var lastFullReport: ScheduleFetchReport?
    private(set) var lastPollReport: ScheduleFetchReport?
    /// Allocated before every fetch; only the newest-started, non-cancelled fetch may publish a report.
    @ObservationIgnored private var diagnosticsGeneration = 0
    /// The newest full refresh. A poll may start while it runs, and must not discard its report or log entries.
    @ObservationIgnored private var fullDiagnosticsGeneration = 0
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

    /// Play last accepted from a targeted poll, per event, with the request counter value at
    /// acceptance time. Full discovery reconciles against this (see `ScheduleMerge.mergingDiscovery`):
    /// a discovery that started before acceptance cannot undo the accepted play. Memory only.
    struct AcceptedTargeted: Equatable, Sendable {
        var game: Game
        var acceptedAfterGeneration: Int
    }

    @ObservationIgnored private var acceptedTargetedByID: [String: AcceptedTargeted] = [:]

    /// Games stale enough to lose live presentation: at least three consecutive completed poll misses during
    /// active demand while still within their sport's live-validity ceiling. Memory only; persisted status
    /// and scores are never rewritten.
    private(set) var staleLiveGameIDs: Set<String> = []

    func consecutiveLiveMisses(for id: String) -> Int {
        liveCoverageByGameID[id]?.consecutiveMisses ?? 0
    }

    @ObservationIgnored private let client: ESPNScheduleClient
    /// Site-scoreboard eligibility handed to the poll planner (#07/#08). Production uses the
    /// catalog default; tests inject a reduced set to exercise the rollback to the original
    /// poll path through the real store. Not a setting: no UI, no persistence.
    @ObservationIgnored private let siteScoreboardEligibleLeagues: Set<ScoreboardLeagueKey>
    @ObservationIgnored private let cache: JSONFileStore<ScheduleSnapshot>
    @ObservationIgnored private var pollTask: Task<Void, Never>?
    /// Screens/players currently showing live content. The poll loop runs while this is non-empty.
    @ObservationIgnored private var liveOwners: Set<UUID> = []
    /// Cached hero refresh targets (#11): the union of every Games screen's currently published
    /// Featured hero IDs. Exposed for the future refresh coordinator; selection only — this set
    /// starts no fetches and is distinct from the broader live lease (`liveOwners`/`pollingGames`).
    private(set) var heroTargetIDs: Set<String> = []
    /// Per-owner hero target contributions behind `heroTargetIDs`; mirrors `liveOwners` ownership.
    @ObservationIgnored private var heroTargetsByOwner: [UUID: Set<String>] = [:]
    /// Rollback seam (#12): when disabled, the hero coordinator never launches and every
    /// trigger behaves exactly as before hero prioritization (atomic discovery, polls only).
    @ObservationIgnored private let heroPrioritizationEnabled: Bool
    /// Hero ids already attempted by a poll since the last coordinator trigger reset
    /// (refresh start / foreground return). Prevents duplicate hero fetches within one
    /// cycle while letting genuinely new arrivals launch promptly.
    @ObservationIgnored private var heroAttemptedIDs: Set<String> = []
    @ObservationIgnored private let sleep: @MainActor (Duration) async throws -> Void
    /// Monotonic clock for poll start deadlines (injected in tests; never wall time).
    @ObservationIgnored private let elapsed: @MainActor () -> Duration

    /// A busy fetch owns the next wake-up. Its completion reevaluates current lease demand.
    @ObservationIgnored private var isLivePolling = false
    @ObservationIgnored private var pollEpoch = 0
    @ObservationIgnored private var lastCoveringAttemptStartedAt: Duration?
    @ObservationIgnored private var activePoll: PollContext?
    /// Polled ids accepted (validly merged or appended) by the active poll so far. Coverage is
    /// acceptance, not presence (#05): only covered ids reset misses; uncovered targets (surfaced
    /// by the merge but not accumulated here) count one miss at poll end via the covered complement.
    @ObservationIgnored private var activePollCoveredIDs: Set<String> = []
    @ObservationIgnored private var activePollPublishedAt: [LeagueQuery: Date] = [:]

    private struct PollContext {
        let id: UUID
        let epoch: Int
        let generation: Int
        let diagnosticsGeneration: Int
        let targetsByQuery: [LeagueQuery: [String]]
        let startedRevision: Int
        /// #07: planner output for this poll's targets, the cached target copies the targeted
        /// fetch validates against, site-query -> event IDs for incremental coverage resets,
        /// and whether the targeted path runs at all (only when the plan has site requests;
        /// otherwise the original poll path below is preserved exactly).
        let plan: ScheduleRequestPlan
        let targetGames: [Game]
        let siteTargetsByQuery: [LeagueQuery: [String]]
        let usedTargeted: Bool
    }

    init(
        client: ESPNScheduleClient = ESPNScheduleClient(),
        cache: JSONFileStore<ScheduleSnapshot> = JSONFileStore(fileURL: StorageLocation.scheduleCacheFile),
        sleep: @escaping @MainActor (Duration) async throws -> Void = { try await Task.sleep(for: $0) },
        elapsed: @escaping @MainActor () -> Duration = { .seconds(ProcessInfo.processInfo.systemUptime) },
        siteScoreboardEligibleLeagues: Set<ScoreboardLeagueKey> = LeagueCatalog.siteScoreboardEligibleLeagues,
        heroPrioritizationEnabled: Bool = true
    ) {
        self.client = client
        self.siteScoreboardEligibleLeagues = siteScoreboardEligibleLeagues
        self.heroPrioritizationEnabled = heroPrioritizationEnabled
        self.cache = cache
        self.sleep = sleep
        self.elapsed = elapsed
    }

    /// Demo only: the clock the Games feed is built at. Nil in production (always the real clock); set solely by the
    /// DEBUG preview initializer, so the demo feed cannot change with the time of day. Observed (not ignored) so the
    /// DEBUG test seam below can move the pinned clock under a hosted Games screen and re-render its feed exactly
    /// as a minute timeline rebuild would; in production it never changes after construction.
    private(set) var pinnedFeedNow: Date?

    /// The instant a Games screen builds its feed at: the demo's pinned clock, otherwise `real`.
    func feedNow(_ real: Date) -> Date { pinnedFeedNow ?? real }

    #if DEBUG
    /// Preview/test seeding: in-memory games, cache pointed at a throwaway file.
    convenience init(
        previewGames: [Game],
        feedNow: Date? = nil,
        client: ESPNScheduleClient = ESPNScheduleClient(loader: OfflineScheduleLoader()),
        sleep: @escaping @MainActor (Duration) async throws -> Void = { try await Task.sleep(for: $0) },
        elapsed: @escaping @MainActor () -> Duration = { .seconds(ProcessInfo.processInfo.systemUptime) },
        siteScoreboardEligibleLeagues: Set<ScoreboardLeagueKey> = LeagueCatalog.siteScoreboardEligibleLeagues,
        heroPrioritizationEnabled: Bool = true
    ) {
        self.init(
            client: client,
            cache: JSONFileStore(fileURL: URL.temporaryDirectory.appending(path: "spotter-preview-schedule-\(UUID().uuidString).json")),
            sleep: sleep, elapsed: elapsed,
            siteScoreboardEligibleLeagues: siteScoreboardEligibleLeagues,
            heroPrioritizationEnabled: heroPrioritizationEnabled)
        publishGames(previewGames)
        pinnedFeedNow = feedNow
        lastFullFetch = .now
    }
    #endif

    isolated deinit {
        pollTask?.cancel()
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
            // #12 point 6: heroes that arrived during this refresh (and were not yet
            // attempted) are serviced promptly; poll deadlines govern from there.
            startHeroPollIfNeeded()
            scheduleNextPoll()
        }

        let now = Date()
        requestGeneration += 1
        let generation = requestGeneration
        diagnosticsGeneration += 1
        let diagnostics = diagnosticsGeneration
        fullDiagnosticsGeneration = diagnostics
        // #12: hero demand is serviced concurrently with discovery, never after it.
        // Resetting the cycle's attempted set makes this refresh a fresh hero trigger;
        // heroes arriving later are caught by the re-evaluation seams. Discovery stays
        // atomic and owns `lastFullFetch`/`refreshProblem` exactly as before.
        heroAttemptedIDs = []
        startHeroPollIfNeeded()
        let result = await client.fetch(
            LeagueCatalog.defaultQueries, now: now, calendar: .current,
            onDiagnostic: diagnosticSink(generation: diagnostics), kind: .full)
        // A cancelled (possibly partial) fetch must publish nothing.
        guard !Task.isCancelled else { return }
        publishReport(enrichedFullReport(result.report), generation: diagnostics)

        let outcome = ScheduleRefreshOutcome.apply(result: result, cached: games, lastFullFetch: lastFullFetch, now: now)
        refreshProblem = outcome.problem
        guard !result.isCompleteFailure else { return }

        // Reconcile against accepted targeted play by generation (#05): a poll that accepted play
        // after this discovery started keeps it; this discovery still applies metadata and every
        // uncovered event wholesale. The outcome above supplies only problem/lastFullFetch here.
        let pendingTargetedIDs = activePoll.map { Set($0.targetsByQuery.values.flatMap { $0 }) } ?? []
        let merged = ScheduleMerge.mergingDiscovery(
            cached: games, result: result, now: now,
            targetedAccepted: acceptedTargetedByID.mapValues(\.game),
            targetedAcceptedAfterGeneration: acceptedTargetedByID.mapValues(\.acceptedAfterGeneration),
            discoveryGeneration: generation, pendingTargetedIDs: pendingTargetedIDs)
        publishGames(merged)
        reconcileCoverageAfterPublish(merged, freshIDs: Set(result.games.map(\.id)))
        pruneAcceptedTargetedAfterDiscovery(published: merged, discoveryGames: result.games)
        newestPublishedFullGeneration = generation
        lastFullFetch = outcome.lastFullFetch
        await saveSnapshot()
    }

    /// One targeted live poll. The lease scheduler enforces the deadline before calling.
    func refreshLive() async {
        await refreshLive(targetGames: nil)
    }

    /// The shared poll core: `targetGames == nil` polls every poll-worthy game (the lease
    /// loop); a scoped set polls exactly those games (the #12 hero coordinator).
    private func refreshLive(targetGames: [Game]?) async {
        guard let context = beginLivePoll(targetGames: targetGames) else { return }
        // Attempted-bookkeeping outcome (#12 correction): only a cancellation discard
        // un-marks this poll's targets; completion and supersession-by-discovery count
        // the targets as attempted at finish time (see `finishPoll`).
        var discardedByCancellation = false
        defer { finishPoll(context, discardedByCancellation: discardedByCancellation) }

        let result: ScheduleFetchResult
        if context.usedTargeted {
            // #07: execute the planner's site requests with bounded fallback (client-owned).
            result = await client.fetchTargeted(
                plan: context.plan, cachedGames: context.targetGames, now: Date(),
                calendar: .current,
                onDiagnostic: diagnosticSink(generation: context.diagnosticsGeneration),
                onQueryResult: pollResultSink(contextID: context.id), kind: .poll)
        } else {
            // Preserved original path: the planner yielded no site requests for these targets.
            let ordered = context.targetsByQuery.keys.sorted { Self.sortKey($0) < Self.sortKey($1) }
            result = await client.fetch(
                ordered, now: Date(), calendar: .current,
                onDiagnostic: diagnosticSink(generation: context.diagnosticsGeneration),
                onQueryResult: pollResultSink(contextID: context.id), kind: .poll)
        }
        guard pollFenceIsCurrent(context) else {
            lastDiscardedPollReason =
                (Task.isCancelled || context.epoch != pollEpoch) ? .cancelled : .supersededByFullRefresh
            discardedByCancellation = lastDiscardedPollReason == .cancelled
            return
        }
        // Batch merge kept for exactness (a fallback leg completing after its poll query); identical
        // results are a no-op in `publishGames`, revision included. Coverage is evaluated on
        // acceptance: covered targets reset, uncovered/omitted targets take one miss each.
        let batchMerge = result.games.isEmpty
            ? nil : ScheduleMerge.mergingPollWithCoverage(cached: games, polled: result.games)
        let coveredIDs = activePollCoveredIDs.union(batchMerge?.coveredIDs ?? [])
        publishReport(
            enrichedPollReport(result.report, context: context, coveredIDs: coveredIDs),
            generation: context.diagnosticsGeneration)
        evaluatePollCoverage(context, coveredIDs: coveredIDs)
        if let batchMerge {
            publishGames(batchMerge.games)
            recordAcceptedTargeted(coveredIDs: batchMerge.coveredIDs)
            reconcileCoverageAfterPublish(games, freshIDs: batchMerge.coveredIDs)
        }
        // At most one snapshot save per completed poll, however many queries published incrementally.
        if gamesRevision != context.startedRevision {
            await saveSnapshot()
        }
    }

    /// Synchronous check-and-set (MainActor-serialized): marks the poll in flight and records its covering
    /// attempt start. Returns nil when a poll is already running or no game needs polling. A poll may
    /// overlap an in-flight full refresh at this seam (the lease scheduler still coalesces its own
    /// ticks with full refreshes); per-event generation reconciliation decides what may publish.
    private func beginLivePoll(targetGames: [Game]? = nil) -> PollContext? {
        guard !isLivePolling, !Task.isCancelled else { return nil }
        let now = Date()
        let pollGames = targetGames ?? Self.pollTargetGames(in: games, now: now)
        guard !pollGames.isEmpty else { return nil }

        var targetsByQuery: [LeagueQuery: [String]] = [:]
        for game in pollGames {
            targetsByQuery[LeagueCatalog.pollQuery(for: game.league), default: []].append(game.id)
        }
        // #07: plan deduplicated single-day site requests for these targets in the planner
        // (calendar per the store's existing convention); URL building stays in ESPNClient.
        let plan = ScheduleRequestPlanner.plan(
            targets: pollGames.map {
                ScheduleRequestPlanner.Target(
                    eventID: $0.id, sport: $0.league.sport, leagueSlug: $0.league.slug,
                    scheduledStart: $0.startDate)
            },
            calendar: .current, eligibleLeagues: siteScoreboardEligibleLeagues)
        var siteTargetsByQuery: [LeagueQuery: [String]] = [:]
        for request in plan.requests {
            let query = LeagueCatalog.siteScoreboardQuery(sport: request.sport, slug: request.leagueSlug)
            var ids = siteTargetsByQuery[query] ?? []
            for id in request.eventIDs where !ids.contains(id) { ids.append(id) }
            siteTargetsByQuery[query] = ids
        }
        if heroPrioritizationEnabled {
            heroAttemptedIDs.formUnion(Set(targetsByQuery.values.flatMap { $0 }).intersection(heroTargetIDs))
        }
        isLivePolling = true
        lastCoveringAttemptStartedAt = elapsed()
        requestGeneration += 1
        diagnosticsGeneration += 1
        let context = PollContext(
            id: UUID(), epoch: pollEpoch, generation: requestGeneration,
            diagnosticsGeneration: diagnosticsGeneration, targetsByQuery: targetsByQuery,
            startedRevision: gamesRevision, plan: plan, targetGames: pollGames,
            siteTargetsByQuery: siteTargetsByQuery, usedTargeted: !plan.requests.isEmpty)
        activePoll = context
        activePollCoveredIDs = []
        activePollPublishedAt = [:]
        return context
    }

    private func finishPoll(_ context: PollContext, discardedByCancellation: Bool = false) {
        if activePoll?.id == context.id {
            activePoll = nil
            activePollCoveredIDs = []
            activePollPublishedAt = [:]
        }
        isLivePolling = false
        // #12 attempted bookkeeping, authoritative at finish time (#12 correction): a
        // refresh/foreground reset during this poll's flight may have cleared the cycle
        // set, and a game may have become a hero mid-flight -- both are reconciled here
        // against the CURRENT hero set, so a finished poll's actual targets count as
        // attempted and never re-fetch immediately. A poll discarded by cancellation
        // (last-owner loss / cancelled task) produced nothing, so its targets are
        // un-marked instead: renewed demand (owner/foreground return) re-services them
        // promptly rather than waiting out the deadline. Supersession by a later
        // discovery counts as serviced (the newer discovery already covered the heroes).
        if heroPrioritizationEnabled {
            let finishedTargetIDs = Set(context.targetsByQuery.values.flatMap { $0 })
                .union(context.siteTargetsByQuery.values.flatMap { $0 })
            if discardedByCancellation {
                heroAttemptedIDs.subtract(finishedTargetIDs)
            } else {
                heroAttemptedIDs.formUnion(finishedTargetIDs.intersection(heroTargetIDs))
            }
        }
        // #12 point 6: heroes that arrived while this poll was in flight chain promptly.
        startHeroPollIfNeeded()
        scheduleNextPoll()
    }

    /// A poll is superseded only by a full discovery that started after it; a full discovery that
    /// started earlier (lower generation) publishes first without fencing this poll out, and the
    /// poll's per-event merge then reconciles against the published games.
    private func pollFenceIsCurrent(_ context: PollContext) -> Bool {
        activePoll?.id == context.id && context.epoch == pollEpoch
            && newestPublishedFullGeneration <= context.generation && !Task.isCancelled
    }

    private func pollResultSink(contextID: UUID) -> @Sendable (LeagueQuery, [Game]) async -> Void {
        { [weak self] query, games in await self?.publishPolledQuery(query, games: games, contextID: contextID) }
    }

    /// Incremental publication of one completed poll query while slower queries remain in flight.
    /// Fenced by poll identity, epoch (last-owner cancellation) and full-refresh generation; a late or
    /// superseded delivery changes nothing.
    private func publishPolledQuery(_ query: LeagueQuery, games: [Game], contextID: UUID) {
        guard let context = activePoll, context.id == contextID,
            context.epoch == pollEpoch, newestPublishedFullGeneration <= context.generation, !Task.isCancelled
        else { return }
        activePollPublishedAt[query] = Date()
        let merge = ScheduleMerge.mergingPollWithCoverage(cached: self.games, polled: games)
        activePollCoveredIDs.formUnion(merge.coveredIDs)
        // Coverage is acceptance (#05): only a validly merged target resets its misses immediately,
        // final or unchanged score included. An uncovered target keeps its count here and takes
        // exactly one miss at poll end; the stored game itself is untouched either way.
        let candidateTargets = (context.targetsByQuery[query] ?? [])
            + (context.siteTargetsByQuery[query] ?? [])
        for id in candidateTargets where merge.coveredIDs.contains(id) {
            liveCoverageByGameID[id] = LiveCoverage(consecutiveMisses: 0, verified: true)
        }
        guard !games.isEmpty else { return }
        publishGames(merge.games)
        recordAcceptedTargeted(coveredIDs: merge.coveredIDs)
        reconcileCoverageAfterPublish(self.games, freshIDs: merge.coveredIDs)
    }

    /// Records the just-published merged games as accepted targeted play, stamped with the current
    /// request counter so a discovery that started before now cannot undo them.
    private func recordAcceptedTargeted(coveredIDs: Set<String>) {
        guard !coveredIDs.isEmpty else { return }
        let byID = Dictionary(games.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for id in coveredIDs {
            guard let game = byID[id] else { continue }
            acceptedTargetedByID[id] = AcceptedTargeted(game: game, acceptedAfterGeneration: requestGeneration)
        }
    }

    /// After a discovery publish, targeted records are superseded exactly where discovery applied
    /// wholesale (published == discovery copy); protected play keeps its record. Records for games
    /// no longer stored are pruned.
    private func pruneAcceptedTargetedAfterDiscovery(published: [Game], discoveryGames: [Game]) {
        let publishedByID = Dictionary(published.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let discoveryByID = Dictionary(discoveryGames.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for id in Array(acceptedTargetedByID.keys) {
            guard let publishedGame = publishedByID[id] else {
                acceptedTargetedByID.removeValue(forKey: id)
                continue
            }
            if let discovery = discoveryByID[id], publishedGame == discovery {
                acceptedTargetedByID.removeValue(forKey: id)
            }
        }
    }

    /// Poll-end coverage: covered targets were already reset (incrementally and here for fallback legs);
    /// every other target of a completed poll takes exactly one miss — omitted, uncovered or failed
    /// (the per-query split is recorded in diagnostics). Full refreshes never count here.
    /// Discarded polls never reach here.
    private func evaluatePollCoverage(_ context: PollContext, coveredIDs: Set<String>) {
        for targets in context.targetsByQuery.values {
            for id in targets where coveredIDs.contains(id) {
                liveCoverageByGameID[id] = LiveCoverage(consecutiveMisses: 0, verified: true)
            }
        }
        for targets in context.targetsByQuery.values {
            for id in targets where !coveredIDs.contains(id) {
                var coverage = liveCoverageByGameID[id] ?? LiveCoverage()
                coverage.consecutiveMisses += 1
                liveCoverageByGameID[id] = coverage
            }
        }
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
        acceptedTargetedByID = acceptedTargetedByID.filter { present.contains($0.key) }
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

    /// The newest-started fetch and the newest full refresh may record; an older poll may not.
    private func recordsDiagnostics(_ generation: Int) -> Bool {
        generation == diagnosticsGeneration || generation == fullDiagnosticsGeneration
    }

    /// Sink for the client's live events. Accepts only non-cancelled fetches that may still record.
    /// Poll query summaries are enriched with that query's target counts and publication time.
    private func recordDiagnostic(_ event: ScheduleFetchEvent, generation: Int) {
        guard recordsDiagnostics(generation), !Task.isCancelled else { return }
        var event = event
        if case .queryFinished(let diagnostic) = event, let context = activePoll,
            context.diagnosticsGeneration == generation
        {
            if context.usedTargeted {
                // #07 client diagnostics already carry truthful per-leg target counts;
                // preserve them and add only the publication time.
                event = .queryFinished(
                    diagnostic.enriched(
                        matched: diagnostic.matchedTargetCount,
                        missing: diagnostic.missingTargetCount,
                        failed: diagnostic.failedTargetCount,
                        publishedAt: activePollPublishedAt[diagnostic.query]))
            } else if let targets = context.targetsByQuery[diagnostic.query] {
                let matched = targets.filter { activePollCoveredIDs.contains($0) }.count
                let unmatched = targets.count - matched
                let succeeded = diagnostic.hasSuccessfulLeg
                event = .queryFinished(
                    diagnostic.enriched(
                        matched: matched, missing: succeeded ? unmatched : 0, failed: succeeded ? 0 : unmatched,
                        publishedAt: activePollPublishedAt[diagnostic.query]))
            }
        }
        if case .queryFinished = event {} else if !verboseRequestLogging { return }
        diagnosticLog.append(event)
        diagnosticLogRevision += 1
    }

    private func diagnosticSink(generation: Int) -> @Sendable (ScheduleFetchEvent) async -> Void {
        { [weak self] event in await self?.recordDiagnostic(event, generation: generation) }
    }

    #if DEBUG
    /// Test seam (#12): pins the full-fetch stamp so foreground-threshold tests are
    /// deterministic without waiting out the 300 s policy in wall-clock time.
    func setLastFullFetchForTesting(_ date: Date?) {
        lastFullFetch = date
    }

    /// Test seam (#13): moves the pinned feed clock under a hosted Games screen, so a
    /// kickoff crossing re-renders through the real view wiring with no user input.
    func setPinnedFeedNowForTesting(_ date: Date?) {
        pinnedFeedNow = date
    }

    func seedDiagnosticsForPreview(report: ScheduleFetchReport?, events: [ScheduleFetchEvent], verbose: Bool = true) {
        lastFetchReport = report
        verboseRequestLogging = verbose
        for event in events { diagnosticLog.append(event) }
        diagnosticLogRevision += 1
    }
    #endif

    private func publishReport(_ report: ScheduleFetchReport?, generation: Int) {
        guard recordsDiagnostics(generation), let report else { return }
        guard generation == diagnosticsGeneration else {
            // A poll started after this full refresh, so the poll's report stays the newest one.
            lastFullReport = report
            return
        }
        if report != lastFetchReport { lastFetchReport = report }
    }

    private func enrichedFullReport(_ report: ScheduleFetchReport?) -> ScheduleFetchReport? {
        guard let report else { return nil }
        let publishedAt = Date()
        return report.enriched(
            publishedAt: publishedAt,
            diagnostics: report.queries.map { $0.enriched(matched: 0, missing: 0, failed: 0, publishedAt: publishedAt) })
    }

    private func enrichedPollReport(
        _ report: ScheduleFetchReport?, context: PollContext, coveredIDs: Set<String>
    ) -> ScheduleFetchReport? {
        guard let report else { return nil }
        if context.usedTargeted {
            // #07: keep the client's per-leg matched/missing/failed counts; add publication time.
            return report.enriched(
                publishedAt: Date(),
                diagnostics: report.queries.map { diagnostic in
                    diagnostic.enriched(
                        matched: diagnostic.matchedTargetCount,
                        missing: diagnostic.missingTargetCount,
                        failed: diagnostic.failedTargetCount,
                        publishedAt: activePollPublishedAt[diagnostic.query])
                })
        }
        let diagnostics = report.queries.map { diagnostic -> ScheduleQueryDiagnostic in
            guard let targets = context.targetsByQuery[diagnostic.query] else {
                return diagnostic.enriched(
                    matched: diagnostic.matchedTargetCount, missing: diagnostic.missingTargetCount,
                    failed: diagnostic.failedTargetCount, publishedAt: activePollPublishedAt[diagnostic.query])
            }
            let matched = targets.filter { coveredIDs.contains($0) }.count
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
        // #12 point 2: a foreground return is a hero trigger. Below the 300 s discovery
        // threshold, hero demand is due at this trigger even inside the 30 s poll deadline;
        // the hero poll's own start re-anchors the next deadline (no burst, no skipped-tick
        // catch-up). At/above the threshold, `refresh()` launches the hero poll alongside
        // discovery. Disabled, the reset is inert and this is the pre-#12 path exactly.
        heroAttemptedIDs = []
        if RefreshPolicy.shouldRefreshOnForeground(lastFetch: lastFullFetch, now: Date()) {
            await refresh()
        } else {
            startHeroPollIfNeeded()
            scheduleNextPoll()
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
            startHeroPollIfNeeded()
            scheduleNextPoll()
        } else if !wasEmpty, liveOwners.isEmpty {
            pollTask?.cancel()
            pollTask = nil
            pollEpoch += 1
        }
    }

    /// Publishes one Games screen's hero refresh targets (#11). Idempotent: re-publishing an
    /// owner's unchanged set (repeated renders, minute timeline rebuilds) changes nothing and
    /// writes no observed state. The cached union is available as soon as the feed is built,
    /// cached games included, without waiting for any refresh to finish.
    func setHeroTargets(_ ids: Set<String>, owner: UUID) {
        guard heroTargetsByOwner[owner] != ids else { return }
        if ids.isEmpty {
            heroTargetsByOwner.removeValue(forKey: owner)
        } else {
            heroTargetsByOwner[owner] = ids
        }
        let previousHeroTargetIDs = heroTargetIDs
        refreshHeroTargetIDs()
        // #12 point 6: newly arrived heroes are serviced promptly when an owner is live,
        // including mid-refresh; repeats coalesce through the attempted set.
        if heroTargetIDs != previousHeroTargetIDs { startHeroPollIfNeeded() }
    }

    /// Removes one owner's hero demand when its screen disappears. Only that owner's
    /// contribution goes away; other owners keep theirs, and the last removal clears the cache.
    func removeHeroTargets(owner: UUID) {
        guard heroTargetsByOwner.removeValue(forKey: owner) != nil else { return }
        refreshHeroTargetIDs()
    }

    private func refreshHeroTargetIDs() {
        let union = Set(heroTargetsByOwner.values.flatMap { $0 })
        guard union != heroTargetIDs else { return }
        heroTargetIDs = union
    }

    /// Hero games worth a targeted fetch right now: stored poll-target games currently
    /// published as heroes and not yet attempted this coordinator cycle. Requires a live
    /// owner -- cached hero presence alone never starts work while suspended/backgrounded
    /// (the lease drops with the scene; #11 advisory).
    private func uncoveredHeroGames() -> [Game] {
        guard heroPrioritizationEnabled, !heroTargetIDs.isEmpty, !liveOwners.isEmpty else { return [] }
        let activeTargets = activePoll.map { Set($0.targetsByQuery.values.flatMap { $0 }) } ?? []
        return Self.pollTargetGames(in: games, now: Date()).filter {
            heroTargetIDs.contains($0.id)
                && !heroAttemptedIDs.contains($0.id)
                && !activeTargets.contains($0.id)
        }
    }

    /// The #12 coordinator entry: launches ONE hero-scoped poll through the existing poll
    /// machinery (same `pollTask`, epoch fences and generation reconciliation) when
    /// uncovered hero demand exists -- inside the existing poll loop/store, no second
    /// timer. Safe from every seam (refresh start/end, foreground, lease arrival, hero
    /// publish, poll end): `isLivePolling` plus the attempted set coalesce repeats, and
    /// `Task.immediate` makes the poll's synchronous begin (which sets `isLivePolling`)
    /// complete before any competing seam can launch a duplicate.
    private func startHeroPollIfNeeded() {
        guard heroPrioritizationEnabled, !isLivePolling, !Task.isCancelled else { return }
        guard !uncoveredHeroGames().isEmpty else { return }
        pollTask?.cancel()  // Supersede the sleeping deadline timer; the hero start re-anchors it.
        pollTask = Task.immediate { [weak self] in await self?.refreshLiveHeroPoll() }
    }

    /// A hero poll: the ordinary poll core scoped to the currently uncovered hero targets,
    /// so unsupported sports ride the same planner/pollQuery plumbing as any poll.
    private func refreshLiveHeroPoll() async {
        let heroes = uncoveredHeroGames()
        guard !heroes.isEmpty else { return }
        await refreshLive(targetGames: heroes)
    }

    /// Only one timer or poll. If a full refresh crosses the deadline, let its completion
    /// arm the next timer instead of sleeping a new interval from the missed deadline.
    private func scheduleNextPoll() {
        guard !isLivePolling, !isRefreshing,
              let interval = RefreshPolicy.pollInterval(liveContentVisible: !liveOwners.isEmpty) else { return }
        pollTask?.cancel()
        pollTask = Task { [weak self, sleep, elapsed, lastCoveringAttemptStartedAt] in
            let delay = RefreshPolicy.pollSleepDuration(lastStartedAt: lastCoveringAttemptStartedAt, now: elapsed())
            if delay > .zero {
                do { try await sleep(delay) } catch { return }
            }
            guard let self, !Task.isCancelled, !self.liveOwners.isEmpty,
                  !self.isRefreshing, !self.isLivePolling else { return }
            if !Self.needsPolling(in: self.games, now: Date()) {
                do { try await sleep(interval) } catch { return }
                if !Task.isCancelled { self.scheduleNextPoll() }
                return
            }
            await self.refreshLive()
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
