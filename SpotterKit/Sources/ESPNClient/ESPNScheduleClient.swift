import Foundation
import SpotterModels

public actor ESPNScheduleClient {
    private let loader: any HTTPDataLoading

    public init(loader: any HTTPDataLoading = URLSessionLoader()) {
        self.loader = loader
    }

    public func fetch(_ queries: [LeagueQuery], now: Date, calendar: Calendar) async -> ScheduleFetchResult {
        let loader = loader
        let outcomes = await withTaskGroup(of: (Int, [Game]?).self) { group in
            for (index, query) in queries.enumerated() {
                for url in ScheduleRequestBuilder.urls(for: query, now: now, calendar: calendar) {
                    group.addTask { (index, await Self.load(url, query: query, loader: loader)) }
                }
            }
            var gamesByQuery: [Int: [Game]] = [:]
            var failed: Set<Int> = []
            for await (index, games) in group {
                if let games { gamesByQuery[index, default: []].append(contentsOf: games) } else { failed.insert(index) }
            }
            return (gamesByQuery, failed)
        }

        var seen: Set<String> = []
        var merged: [Game] = []
        for index in queries.indices {
            for game in outcomes.0[index] ?? [] where seen.insert(game.id).inserted { merged.append(game) }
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
