import Foundation
import Matching
import Observation
import SpotterModels
import SpotterSearch

/// Debounced, generation-guarded search state. Memory-only: queries, snapshots and results are never persisted.
///
/// Two independent workers feed one result: the schedule worker (teams and games, cheap, reruns on every games
/// change) and the channel worker (bounded scan of the playlists, cached per
/// `(normalized query, content revision, enabled source IDs)`). A games-only update reuses the cached or in-flight
/// channel section, so live scores never rescan channels or flicker `isSearching`.
@MainActor
@Observable
final class SearchStore {
    static let debounce = Duration.milliseconds(250)
    static let channelProblem = "Couldn't search your channels."

    private(set) var results = SearchResults.empty
    private(set) var isSearching = false
    private(set) var problem: String?

    private let now: @MainActor () -> Date
    private let calendar: Calendar
    private let sleep: @Sendable (Duration) async throws -> Void
    private let searchSchedule: @Sendable (String, [Game], Date, Calendar) async throws -> SearchResults
    private let searchChannels: @Sendable (String, SearchSnapshot) async throws -> SearchResults

    // Never observed, persisted or hashed on the main actor beyond these small keys.
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var workCounter = 0
    @ObservationIgnored private var currentQuery = ""
    @ObservationIgnored private var currentEnabled: Set<SourceID>?
    @ObservationIgnored private var snapshotCache: CachedSnapshot?
    @ObservationIgnored private var channelCache: CachedChannels?
    @ObservationIgnored private var channelWork: ChannelWork?
    @ObservationIgnored private var scheduleWork: ScheduleWork?
    @ObservationIgnored private var debounceTask: Task<Void, any Error>?

    init(
        now: @escaping @MainActor () -> Date = Date.init,
        calendar: Calendar = .current,
        sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) },
        searchSchedule: @escaping @Sendable (String, [Game], Date, Calendar) async throws -> SearchResults = {
            try await SearchEngine.searchScheduleOffMain($0, games: $1, now: $2, calendar: $3)
        },
        searchChannels: @escaping @Sendable (String, SearchSnapshot) async throws -> SearchResults = {
            try await SearchEngine.searchChannelsOffMain($0, snapshot: $1)
        }
    ) {
        self.now = now
        self.calendar = calendar
        self.sleep = sleep
        self.searchSchedule = searchSchedule
        self.searchChannels = searchChannels
    }

    // MARK: Keys

    private struct SourceKey: Equatable {
        let contentRevision: Int
        let enabled: Set<SourceID>
    }

    private struct ChannelKey: Equatable {
        let query: String
        let source: SourceKey
    }

    private struct CachedSnapshot {
        let key: SourceKey
        let snapshot: SearchSnapshot
    }

    private struct CachedChannels {
        let key: ChannelKey
        let results: SearchResults
    }

    private struct ChannelWork {
        let id: Int
        let key: ChannelKey
        let task: Task<SearchResults, any Error>
    }

    private struct ScheduleWork {
        let id: Int
        let task: Task<SearchResults, any Error>
    }

    private enum ChannelSource {
        case cached(SearchResults)
        case work(ChannelWork)
    }

    // MARK: API

    /// Applies one query/schedule/content state. Safe to call on every change; superseded calls publish nothing.
    func update(
        query: String, games: [Game], gamesRevision: Int, contentRevision: Int, enabledSourceIDs: Set<SourceID>,
        loadContent: @escaping @MainActor @Sendable () async -> [SourceContent]
    ) async {
        // Invalidate everything older before the first suspension point.
        generation += 1
        let gen = generation
        debounceTask?.cancel()
        debounceTask = nil

        if currentEnabled != enabledSourceIDs { applyEnabledChange(enabledSourceIDs) }

        let normalized = SearchEngine.normalizedQuery(query)
        guard !normalized.isEmpty else {
            cancelChannelWork()
            cancelScheduleWork()
            channelCache = nil
            currentQuery = ""
            publish(.empty)
            setProblem(nil)
            setSearching(false)
            return
        }

        let key = ChannelKey(
            query: normalized, source: SourceKey(contentRevision: contentRevision, enabled: enabledSourceIDs))
        let queryChanged = normalized != currentQuery
        currentQuery = normalized
        if let work = channelWork, work.key != key { cancelChannelWork() }

        // Games-only refresh: the channel section for this exact key is cached or already running.
        if let cached = channelCache, cached.key == key {
            setSearching(false)
            await finish(gen: gen, query: query, games: games, channels: .cached(cached.results))
            return
        }
        if let work = channelWork, work.key == key {
            setSearching(true)
            await finish(gen: gen, query: query, games: games, channels: .work(work))
            return
        }

        // New query or content: debounce, then load and scan.
        if queryChanged { publish(.empty) }
        setProblem(nil)
        setSearching(true)
        let waited = await debounced()
        guard waited, gen == generation, !Task.isCancelled else {
            finalizeIfCurrent(gen)
            return
        }
        let work = startChannelWork(key: key, query: query, loadContent: loadContent)
        await finish(gen: gen, query: query, games: games, channels: .work(work))
    }

    /// Invalidates in-flight work and clears the spinner. Published results stay until the next update.
    func cancel() {
        generation += 1
        debounceTask?.cancel()
        debounceTask = nil
        cancelChannelWork()
        cancelScheduleWork()
        setSearching(false)
    }

    // MARK: Workers

    /// The debounce wait lives in a stored task so `cancel()` and any newer update end it promptly.
    /// Returns whether the full interval elapsed.
    private func debounced() async -> Bool {
        let sleep = sleep
        let task = Task { try await sleep(Self.debounce) }
        debounceTask = task
        let outcome = await withTaskCancellationHandler { await task.result } onCancel: { task.cancel() }
        if case .success = outcome { return true }
        return false
    }

    private func startChannelWork(
        key: ChannelKey, query: String, loadContent: @escaping @MainActor @Sendable () async -> [SourceContent]
    ) -> ChannelWork {
        workCounter += 1
        let id = workCounter
        let searchChannels = searchChannels
        let task = Task { @MainActor [weak self] () throws -> SearchResults in
            do {
                let snapshot: SearchSnapshot
                if let cached = self?.snapshotCache, cached.key == key.source {
                    snapshot = cached.snapshot
                } else {
                    let loaded = await loadContent()
                    try Task.checkCancellation()
                    guard let self, self.channelWork?.id == id else { throw CancellationError() }
                    // Never trust the loader's own revision cache to reflect an enable/disable still being saved.
                    let enabled = loaded.filter { key.source.enabled.contains($0.sourceID) }
                    snapshot = SearchSnapshot(games: [], sources: enabled, revision: key.source.contentRevision)
                    self.snapshotCache = CachedSnapshot(key: key.source, snapshot: snapshot)
                }
                let found = try await searchChannels(query, snapshot)
                try Task.checkCancellation()
                guard let self, self.channelWork?.id == id else { throw CancellationError() }
                self.channelCache = CachedChannels(key: key, results: found)
                self.channelWork = nil
                return found
            } catch {
                if let self, self.channelWork?.id == id { self.channelWork = nil }
                throw error
            }
        }
        let work = ChannelWork(id: id, key: key, task: task)
        channelWork = work
        return work
    }

    private func startScheduleWork(query: String, games: [Game]) -> Task<SearchResults, any Error> {
        cancelScheduleWork()
        workCounter += 1
        let searchSchedule = searchSchedule
        let date = now()
        let calendar = calendar
        let task = Task { @MainActor () throws -> SearchResults in
            try await searchSchedule(query, games, date, calendar)
        }
        scheduleWork = ScheduleWork(id: workCounter, task: task)
        return task
    }

    private func finish(gen: Int, query: String, games: [Game], channels source: ChannelSource) async {
        let schedule = startScheduleWork(query: query, games: games)
        let channelResult: Result<SearchResults, any Error>
        let scheduleResult: Result<SearchResults, any Error>
        (scheduleResult, channelResult) = await withTaskCancellationHandler {
            let channelResult: Result<SearchResults, any Error>
            switch source {
            case .cached(let cached): channelResult = .success(cached)
            case .work(let work): channelResult = await work.task.result
            }
            return (await schedule.result, channelResult)
        } onCancel: {
            schedule.cancel()
        }

        guard gen == generation, !Task.isCancelled else {
            finalizeIfCurrent(gen)
            return
        }

        var failed = false
        let scheduleSection: SearchResults
        switch scheduleResult {
        case .success(let value): scheduleSection = value
        case .failure(let error):
            scheduleSection = .empty
            if !(error is CancellationError) { failed = true }
        }
        let channelSection: SearchResults
        switch channelResult {
        case .success(let value): channelSection = value
        case .failure(let error):
            channelSection = .empty
            if !(error is CancellationError) { failed = true }
        }

        publish(SearchResults(
            teams: scheduleSection.teams, games: scheduleSection.games, channels: channelSection.channels,
            hasMoreTeams: scheduleSection.hasMoreTeams, hasMoreGames: scheduleSection.hasMoreGames,
            hasMoreChannels: channelSection.hasMoreChannels))
        setProblem(failed ? Self.channelProblem : nil)
        setSearching(false)
    }

    // MARK: Invalidation

    /// Drops everything keyed by the old enabled set and hides its channels immediately, before any await.
    private func applyEnabledChange(_ enabled: Set<SourceID>) {
        currentEnabled = enabled
        snapshotCache = nil
        channelCache = nil
        cancelChannelWork()
        let kept = results.channels.filter { enabled.contains($0.channel.sourceID) }
        if kept.count != results.channels.count {
            publish(SearchResults(
                teams: results.teams, games: results.games, channels: kept, hasMoreTeams: results.hasMoreTeams,
                hasMoreGames: results.hasMoreGames, hasMoreChannels: results.hasMoreChannels))
        }
    }

    private func cancelChannelWork() {
        channelWork?.task.cancel()
        channelWork = nil
    }

    private func cancelScheduleWork() {
        scheduleWork?.task.cancel()
        scheduleWork = nil
    }

    /// Only the newest update may clear the spinner it owns.
    private func finalizeIfCurrent(_ gen: Int) {
        guard gen == generation else { return }
        setSearching(false)
    }

    // MARK: Guarded writes (`@Observable` notifies on equal assignments)

    private func publish(_ new: SearchResults) {
        if results != new { results = new }
    }

    private func setSearching(_ value: Bool) {
        if isSearching != value { isSearching = value }
    }

    private func setProblem(_ value: String?) {
        if problem != value { problem = value }
    }
}
