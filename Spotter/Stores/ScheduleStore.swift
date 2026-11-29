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

    @ObservationIgnored private let client: ESPNScheduleClient
    @ObservationIgnored private let cache: JSONFileStore<ScheduleSnapshot>
    @ObservationIgnored private var pollTask: Task<Void, Never>?
    /// Screens/players currently showing live content. The poll loop runs while this is non-empty.
    @ObservationIgnored private var liveOwners: Set<UUID> = []
    @ObservationIgnored private let sleep: @MainActor (Duration) async throws -> Void

    init(
        client: ESPNScheduleClient = ESPNScheduleClient(),
        cache: JSONFileStore<ScheduleSnapshot> = JSONFileStore(fileURL: StorageLocation.scheduleCacheFile),
        sleep: @escaping @MainActor (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    ) {
        self.client = client
        self.cache = cache
        self.sleep = sleep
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
        sleep: @escaping @MainActor (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    ) {
        self.init(
            client: client,
            cache: JSONFileStore(fileURL: URL.temporaryDirectory.appending(path: "spotter-preview-schedule-\(UUID().uuidString).json")),
            sleep: sleep)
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
        defer { isRefreshing = false }

        let now = Date()
        diagnosticsGeneration += 1
        let diagnostics = diagnosticsGeneration
        let result = await client.fetch(
            LeagueCatalog.defaultQueries, now: now, calendar: .current, onDiagnostic: diagnosticSink(generation: diagnostics))
        // A cancelled (possibly partial) fetch must publish nothing.
        guard !Task.isCancelled else { return }
        publishReport(result.report, generation: diagnostics)

        let outcome = ScheduleRefreshOutcome.apply(result: result, cached: games, lastFullFetch: lastFullFetch, now: now)
        refreshProblem = outcome.problem
        guard !result.isCompleteFailure else { return }

        publishGames(outcome.games)
        lastFullFetch = outcome.lastFullFetch
        fullRefreshGeneration += 1
        await saveSnapshot()
    }

    func refreshLive() async {
        guard !isRefreshing else { return }
        let now = Date()
        let queries = Set(Self.pollLeagues(in: games, now: now).map(LeagueCatalog.pollQuery(for:)))
        guard !queries.isEmpty else { return }

        let generation = fullRefreshGeneration
        diagnosticsGeneration += 1
        let diagnostics = diagnosticsGeneration
        let ordered = queries.sorted { Self.sortKey($0) < Self.sortKey($1) }
        let result = await client.fetch(
            ordered, now: now, calendar: .current, onDiagnostic: diagnosticSink(generation: diagnostics))
        guard !Task.isCancelled else { return }
        // Before the empty-games early return: an all-failure poll must still explain itself.
        publishReport(result.report, generation: diagnostics)
        guard generation == fullRefreshGeneration, !result.games.isEmpty else { return }

        publishGames(ScheduleMerge.mergingPoll(cached: games, polled: result.games))
        await saveSnapshot()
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
    private func recordDiagnostic(_ event: ScheduleFetchEvent, generation: Int) {
        guard generation == diagnosticsGeneration, !Task.isCancelled else { return }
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

    func handleScenePhase(_ phase: ScenePhase) async {
        guard phase == .active,
              RefreshPolicy.shouldRefreshOnForeground(lastFetch: lastFullFetch, now: Date())
        else { return }
        await refresh()
    }

    /// Registers or removes one owner's demand for live score polling. The 30 s loop starts when the first owner
    /// appears and stops when the last leaves; repeating an owner's state never restarts the loop's deadline, and
    /// an owner can only remove its own demand.
    func setLiveContentVisible(_ visible: Bool, owner: UUID) {
        let wasEmpty = liveOwners.isEmpty
        if visible { liveOwners.insert(owner) } else { liveOwners.remove(owner) }
        if wasEmpty, !liveOwners.isEmpty {
            startPolling()
        } else if !wasEmpty, liveOwners.isEmpty {
            pollTask?.cancel()
            pollTask = nil
        }
    }

    private func startPolling() {
        guard let interval = RefreshPolicy.pollInterval(liveContentVisible: true) else { return }
        pollTask?.cancel()
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let sleep = self?.sleep else { return }
                do { try await sleep(interval) } catch { return }
                guard !Task.isCancelled, let self else { return }
                await self.refreshLive()
            }
        }
    }

    func game(id: String) -> Game? {
        games.first { $0.id == id }
    }

    /// Leagues worth a live poll at `now`: games believed live (`isLive(at:)`), or scheduled to start within
    /// 15 minutes (or up to 6 h ago, not yet reported live). Pure, so hosted tests pass an explicit `now`.
    nonisolated static func pollLeagues(in games: [Game], now: Date) -> [League] {
        let soon = now.addingTimeInterval(15 * 60)
        let stale = now.addingTimeInterval(-6 * 3600)
        return games.compactMap { game in
            switch game.status.state {
            case .live where game.isLive(at: now):
                game.league
            case .scheduled where game.startDate <= soon && game.startDate >= stale:
                game.league
            default:
                nil
            }
        }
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
