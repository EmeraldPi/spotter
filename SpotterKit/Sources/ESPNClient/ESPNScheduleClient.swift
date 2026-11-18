import Foundation
import SpotterModels

public actor ESPNScheduleClient {
    private let loader: any HTTPDataLoading

    public init(loader: any HTTPDataLoading = URLSessionLoader()) {
        self.loader = loader
    }

    public func fetch(_ queries: [LeagueQuery], now: Date, calendar: Calendar) async -> ScheduleFetchResult {
        let loader = loader
        struct Key: Hashable { let query: Int; let url: Int }
        let outcomes = await withTaskGroup(of: (Key, [Game]?).self) { group in
            for (index, query) in queries.enumerated() {
                let urls = ScheduleRequestBuilder.urls(for: query, now: now, calendar: calendar)
                for (urlIndex, url) in urls.enumerated() {
                    group.addTask { (Key(query: index, url: urlIndex), await Self.load(url, query: query, loader: loader)) }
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

    private static func load(_ url: URL, query: LeagueQuery, loader: any HTTPDataLoading) async -> [Game]? {
        do {
            let (data, response) = try await loader.data(from: url)
            guard let http = response as? HTTPURLResponse else { throw ESPNError.badResponse }
            guard http.statusCode == 200 else { throw ESPNError.http(status: http.statusCode) }
            switch query.endpoint {
            case .header: return try ESPNHeaderDecoder.decode(data)
            case .siteScoreboard: return try ESPNScoreboardDecoder.decode(data, sport: query.sport)
            }
        } catch {
            return nil
        }
    }
}
