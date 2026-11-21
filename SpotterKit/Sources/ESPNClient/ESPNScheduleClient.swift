import Foundation
import SpotterModels
import SpotterNetworking

public actor ESPNScheduleClient {
    private let loader: any HTTPDataLoading

    private let sleep: @Sendable (Duration) async throws -> Void

    public init(
        loader: any HTTPDataLoading = URLSessionLoader(),
        sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    ) {
        self.loader = loader
        self.sleep = sleep
    }

    public func fetch(_ queries: [LeagueQuery], now: Date, calendar: Calendar) async -> ScheduleFetchResult {
        let loader = loader
        let sleep = sleep
        struct Key: Hashable { let query: Int; let url: Int }
        let outcomes = await withTaskGroup(of: (Key, [Game]?).self) { group in
            for (index, query) in queries.enumerated() {
                let urls = ScheduleRequestBuilder.urls(for: query, now: now, calendar: calendar)
                for (urlIndex, url) in urls.enumerated() {
                    group.addTask { (Key(query: index, url: urlIndex), await Self.load(url, query: query, loader: loader, sleep: sleep)) }
                }
            }
            var results: [Key: [Game]] = [:]
            var failed: Set<Int> = []
            for await (key, games) in group {
                if let games { results[key] = games } else { failed.insert(key.query) }
            }
            return (results, failed)
        }

        // Merge in catalog order, then URL order, so "first occurrence wins" is deterministic.
        var seen: Set<String> = []
        var merged: [Game] = []
        for key in outcomes.0.keys.sorted(by: { ($0.query, $0.url) < ($1.query, $1.url) }) {
            for game in outcomes.0[key] ?? [] where seen.insert(game.id).inserted { merged.append(game) }
        }
        merged.sort { $0.startDate < $1.startDate }
        let failedQueries = queries.indices.filter { outcomes.1.contains($0) }.map { queries[$0] }
        return ScheduleFetchResult(games: merged, failedQueries: failedQueries, attemptedQueryCount: queries.count)
    }

    /// Total attempts per URL (the first request plus one retry).
    private static let maxAttempts = 2
    private static let retryDelay: Duration = .seconds(2)
    private static let requestTimeout: TimeInterval = 15

    private enum Attempt {
        case body(Data)
        case transient
        case terminal
    }

    /// Loads one URL. Only HTTP 500...599 and request timeouts are retried, once, after a fixed delay.
    /// Everything else (429, other statuses, decode errors, offline/DNS/TLS, cancellation) is terminal.
    @concurrent
    private static func load(
        _ url: URL, query: LeagueQuery, loader: any HTTPDataLoading,
        sleep: @Sendable (Duration) async throws -> Void
    ) async -> [Game]? {
        var attempt = 1
        while true {
            if Task.isCancelled { return nil }
            switch await request(url, loader: loader) {
            case .terminal:
                return nil
            case .transient:
                guard attempt < maxAttempts else { return nil }
                do {
                    try Task.checkCancellation()
                    try await sleep(retryDelay)
                } catch { return nil }
                if Task.isCancelled { return nil }
                attempt += 1
            case .body(let data):
                if Task.isCancelled { return nil }
                let games: [Game]
                do {
                    switch query.endpoint {
                    case .header: games = try ESPNHeaderDecoder.decode(data)
                    case .siteScoreboard: games = try ESPNScoreboardDecoder.decode(data, sport: query.sport)
                    }
                } catch {
                    return nil
                }
                return Task.isCancelled ? nil : games
            }
        }
    }

    private static func request(_ url: URL, loader: any HTTPDataLoading) async -> Attempt {
        do {
            let (data, http) = try await loader.data(for: .spotter(url, timeout: requestTimeout))
            if Task.isCancelled { return .terminal }
            switch http.statusCode {
            case 200: return .body(data)
            case 500...599: return .transient
            default: return .terminal
            }
        } catch {
            if Task.isCancelled || error is CancellationError { return .terminal }
            let ns = error as NSError
            guard ns.domain == NSURLErrorDomain else { return .terminal }
            return ns.code == NSURLErrorTimedOut ? .transient : .terminal
        }
    }
}
