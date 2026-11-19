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
    private(set) var lastFullFetch: Date?
    private(set) var isRefreshing = false
    @ObservationIgnored private var fullRefreshGeneration = 0
    private(set) var refreshProblem: String?

    @ObservationIgnored private let client: ESPNScheduleClient
    @ObservationIgnored private let cache: JSONFileStore<ScheduleSnapshot>
    @ObservationIgnored private var pollTask: Task<Void, Never>?

    init(
        client: ESPNScheduleClient = ESPNScheduleClient(),
        cache: JSONFileStore<ScheduleSnapshot> = JSONFileStore(fileURL: StorageLocation.scheduleCacheFile)
    ) {
        self.client = client
        self.cache = cache
    }

    #if DEBUG
    /// Preview/test seeding: in-memory games, cache pointed at a throwaway file.
    convenience init(previewGames: [Game]) {
        self.init(cache: JSONFileStore(fileURL: URL.temporaryDirectory.appending(path: "spotter-preview-schedule.json")))
        games = previewGames
        lastFullFetch = .now
    }
    #endif

    isolated deinit {
        pollTask?.cancel()
    }

    func start() async {
        if let snapshot = try? await cache.load() {
            games = snapshot.games
            lastFullFetch = snapshot.fetchedAt
        }
        await refresh()
    }

    func refresh() async {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }

        let now = Date()
        let result = await client.fetch(LeagueCatalog.defaultQueries, now: now, calendar: .current)

        if result.isCompleteFailure {
            if let lastFullFetch {
                let relative = lastFullFetch.formatted(.relative(presentation: .named))
                refreshProblem = "Couldn't reach ESPN. Showing schedule from \(relative)."
            } else {
                refreshProblem = "Couldn't reach ESPN."
            }
            return
        }

        games = ScheduleMerge.mergingPartialResult(cached: games, result: result)
        lastFullFetch = now
        fullRefreshGeneration += 1
        refreshProblem = result.failedQueries.isEmpty ? nil : "Some leagues couldn't load."
        await saveSnapshot()
    }

    func refreshLive() async {
        guard !isRefreshing else { return }
        let now = Date()
        let queries = Set(pollLeagues(now: now).map(LeagueCatalog.pollQuery(for:)))
        guard !queries.isEmpty else { return }

        let generation = fullRefreshGeneration
        let ordered = queries.sorted { Self.sortKey($0) < Self.sortKey($1) }
        let result = await client.fetch(ordered, now: now, calendar: .current)
        guard !Task.isCancelled, generation == fullRefreshGeneration, !result.games.isEmpty else { return }

        games = ScheduleMerge.mergingPoll(cached: games, polled: result.games)
        await saveSnapshot()
    }

    func handleScenePhase(_ phase: ScenePhase) async {
        guard phase == .active,
              RefreshPolicy.shouldRefreshOnForeground(lastFetch: lastFullFetch, now: Date())
        else { return }
        await refresh()
    }

    func setLiveContentVisible(_ visible: Bool) {
        pollTask?.cancel()
        pollTask = nil
        guard let interval = RefreshPolicy.pollInterval(liveContentVisible: visible) else { return }
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: interval)
                guard !Task.isCancelled, let self else { return }
                await self.refreshLive()
            }
        }
    }

    func game(id: String) -> Game? {
        games.first { $0.id == id }
    }

    private func pollLeagues(now: Date) -> [League] {
        let soon = now.addingTimeInterval(15 * 60)
        let stale = now.addingTimeInterval(-6 * 3600)
        return games.compactMap { game in
            switch game.status.state {
            case .live:
                game.league
            case .scheduled where game.startDate <= soon && game.startDate >= stale:
                game.league
            default:
                nil
            }
        }
    }

    private static func sortKey(_ query: LeagueQuery) -> String {
        "\(query.sport.rawValue)/\(query.leagueSlug ?? "")"
    }

    private func saveSnapshot() async {
        guard let lastFullFetch else { return }
        try? await cache.save(ScheduleSnapshot(fetchedAt: lastFullFetch, games: games))
    }
}
