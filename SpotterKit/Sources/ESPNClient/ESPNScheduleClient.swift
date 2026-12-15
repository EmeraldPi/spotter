import Foundation
import SpotterModels
import SpotterNetworking

public actor ESPNScheduleClient {
    private let loader: any HTTPDataLoading

    private let sleep: @Sendable (Duration) async throws -> Void
    private let timestamp: @Sendable () -> Date
    private let elapsed: @Sendable () async -> Duration

    /// `timestamp` supplies wall-clock event times; `elapsed` is a monotonic clock used only for durations.
    public init(
        loader: any HTTPDataLoading = URLSessionLoader(),
        sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) },
        timestamp: @escaping @Sendable () -> Date = Date.init,
        elapsed: @escaping @Sendable () async -> Duration = { .seconds(ProcessInfo.processInfo.systemUptime) }
    ) {
        self.loader = loader
        self.sleep = sleep
        self.timestamp = timestamp
        self.elapsed = elapsed
    }

    /// `onDiagnostic` is awaited as each attempt, retry and query finishes (never fire-and-forget). It may be called
    /// concurrently from several URL workers.
    ///
    /// `onQueryResult` is a separate, awaited per-completed-query delivery of that query's usable games
    /// (legs combined in URL order, first occurrence of an id wins) so live polls can publish fast queries
    /// while slower ones are still in flight. Full discovery callers leave it unset and stay atomic.
    public func fetch(
        _ queries: [LeagueQuery], now: Date, calendar: Calendar,
        onDiagnostic: @escaping @Sendable (ScheduleFetchEvent) async -> Void = { _ in },
        onQueryResult: @escaping @Sendable (LeagueQuery, [Game]) async -> Void = { _, _ in },
        kind: ScheduleFetchKind = .full
    ) async -> ScheduleFetchResult {
        let loader = loader
        let sleep = sleep
        let timestamp = timestamp
        let elapsed = elapsed
        let startedAt = timestamp()
        let fetchStart = await elapsed()
        let phaseOne = await Self.runPhase(
            queries, now: now, calendar: calendar, loader: loader, sleep: sleep, timestamp: timestamp,
            elapsed: elapsed, onDiagnostic: onDiagnostic, onQueryResult: onQueryResult)

        // Phase 2: one personalized fallback per finally-failed slug-less header discovery. It never recurses and
        // never starts once the task is cancelled.
        var fallbackQueries: [LeagueQuery] = []
        if !Task.isCancelled {
            let failedIndexes = Set(phaseOne.loads.filter { $0.value.games == nil }.map(\.key.query))
            for index in queries.indices where failedIndexes.contains(index) {
                let query = queries[index]
                guard query.endpoint == .header, query.leagueSlug == nil,
                    phaseOne.diagnostics[index]?.outcome != .cancelled
                else { continue }
                let fallback = LeagueQuery(sport: query.sport, leagueSlug: nil, endpoint: .personalized, dates: .range)
                if !fallbackQueries.contains(fallback) { fallbackQueries.append(fallback) }
            }
        }
        // Fallback delivery must obey the same primary precedence as the final batch.
        let primaryIDs = fallbackQueries.isEmpty ? Set<String>() : Set(
            phaseOne.loads.values.flatMap { $0.games?.map(\.id) ?? [] })
        let phaseTwo =
            fallbackQueries.isEmpty
            ? (loads: [:], diagnostics: [ScheduleQueryDiagnostic?]())
            : await Self.runPhase(
                fallbackQueries, now: now, calendar: calendar, loader: loader, sleep: sleep, timestamp: timestamp,
                elapsed: elapsed, onDiagnostic: onDiagnostic, onQueryResult: { query, games in
                    await onQueryResult(query, games.filter { !primaryIDs.contains($0.id) })
                })

        // Merge phase 1 then phase 2, each in catalog order then URL order, so "first occurrence wins" is
        // deterministic and a primary game beats a fallback copy. Failure accounting comes from phase 1 only.
        var seen: Set<String> = []
        var merged: [Game] = []
        var failed: Set<Int> = []
        for (key, load) in phaseOne.loads where load.games == nil { failed.insert(key.query) }
        for loads in [phaseOne.loads, phaseTwo.loads] {
            for key in loads.keys.sorted(by: { ($0.query, $0.url) < ($1.query, $1.url) }) {
                for game in loads[key]?.games ?? [] where seen.insert(game.id).inserted { merged.append(game) }
            }
        }
        merged.sort { $0.startDate < $1.startDate }
        let failedQueries = queries.indices.filter { failed.contains($0) }.map { queries[$0] }
        let report = ScheduleFetchReport(
            queries: (phaseOne.diagnostics + phaseTwo.diagnostics).compactMap { $0 }, timestamp: timestamp(),
            duration: await elapsed() - fetchStart, kind: kind, startedAt: startedAt)
        return ScheduleFetchResult(
            games: merged, failedQueries: failedQueries, attemptedQueryCount: queries.count, report: report)
    }

    private struct Key: Hashable {
        let query: Int
        let url: Int
    }

    /// Runs one set of queries through the shared retry worker: one task per URL, a diagnostic as each query finishes.
    private static func runPhase(
        _ queries: [LeagueQuery], now: Date, calendar: Calendar, loader: any HTTPDataLoading,
        sleep: @escaping @Sendable (Duration) async throws -> Void, timestamp: @escaping @Sendable () -> Date,
        elapsed: @escaping @Sendable () async -> Duration,
        onDiagnostic: @escaping @Sendable (ScheduleFetchEvent) async -> Void,
        onQueryResult: @escaping @Sendable (LeagueQuery, [Game]) async -> Void
    ) async -> (loads: [Key: URLLoad], diagnostics: [ScheduleQueryDiagnostic?]) {
        let plans = queries.map { ScheduleRequestBuilder.urls(for: $0, now: now, calendar: calendar) }
        return await withTaskGroup(of: (Key, URLLoad).self) { group in
            var pending = plans.map(\.count)
            var loads: [Key: URLLoad] = [:]
            var diagnostics: [ScheduleQueryDiagnostic?] = Array(repeating: nil, count: queries.count)
            for (index, query) in queries.enumerated() {
                for (urlIndex, url) in plans[index].enumerated() {
                    group.addTask {
                        let load = await Self.load(
                            url, urlIndex: urlIndex, query: query, loader: loader, sleep: sleep,
                            timestamp: timestamp, elapsed: elapsed, onDiagnostic: onDiagnostic)
                        return (Key(query: index, url: urlIndex), load)
                    }
                }
            }
            for (index, query) in queries.enumerated() where plans[index].isEmpty {
                let diagnostic = Self.summarize(query, loads: [], completedAt: timestamp())
                diagnostics[index] = diagnostic
                await onQueryResult(query, [])
                await onDiagnostic(.queryFinished(diagnostic))
            }
            for await (key, load) in group {
                loads[key] = load
                pending[key.query] -= 1
                guard pending[key.query] == 0 else { continue }
                let ordered = plans[key.query].indices.compactMap { loads[Key(query: key.query, url: $0)] }
                let diagnostic = Self.summarize(queries[key.query], loads: ordered, completedAt: timestamp())
                diagnostics[key.query] = diagnostic
                // Deliver this query's usable games (legs in URL order, first id wins) before its diagnostic,
                // so a live poll can publish the fast query while slower queries are still in flight.
                var seen: Set<String> = []
                var queryGames: [Game] = []
                for leg in ordered {
                    for game in leg.games ?? [] where seen.insert(game.id).inserted { queryGames.append(game) }
                }
                await onQueryResult(queries[key.query], queryGames)
                await onDiagnostic(.queryFinished(diagnostic))
            }
            return (loads, diagnostics)
        }
    }

    /// Total attempts per URL (the first request plus one retry).
    private static let maxAttempts = 2
    private static let retryDelay: Duration = .seconds(2)
    private static let requestTimeout: TimeInterval = 15

    /// One URL's final result plus its attempt history; monotonic offsets are kept until report aggregation.
    private struct URLLoad: Sendable {
        let games: [Game]?
        let outcome: ScheduleDiagnosticOutcome
        let attempts: [ScheduleAttemptDiagnostic]
        let start: Duration
        let end: Duration
    }

    private enum Attempt {
        case body(Data)
        case failure(ScheduleDiagnosticOutcome, transient: Bool)
    }

    private static func summarize(
        _ query: LeagueQuery, loads: [URLLoad], completedAt: Date
    ) -> ScheduleQueryDiagnostic {
        let firstFailure = loads.first { $0.games == nil }
        var ids: Set<String> = []
        for load in loads { for game in load.games ?? [] { ids.insert(game.id) } }
        let start = loads.map(\.start).min() ?? .zero
        let end = loads.map(\.end).max() ?? .zero
        return ScheduleQueryDiagnostic(
            query: query, outcome: firstFailure?.outcome ?? .ok,
            attemptsUsed: loads.map(\.attempts.count).max() ?? 0, requestCount: loads.count,
            duration: end - start, gameCount: ids.count, timestamp: completedAt,
            attempts: loads.flatMap(\.attempts).sorted { ($0.urlIndex, $0.attempt) < ($1.urlIndex, $1.attempt) })
    }

    /// Loads one URL. Only HTTP 500...599 and request timeouts are retried, once, after a fixed delay.
    /// Everything else (429, other statuses, decode errors, offline/DNS/TLS, cancellation) is terminal.
    @concurrent
    private static func load(
        _ url: URL, urlIndex: Int, query: LeagueQuery, loader: any HTTPDataLoading,
        sleep: @Sendable (Duration) async throws -> Void,
        timestamp: @Sendable () -> Date, elapsed: @Sendable () async -> Duration,
        onDiagnostic: @Sendable (ScheduleFetchEvent) async -> Void
    ) async -> URLLoad {
        let label = ScheduleRequestLabel(url: url, query: query)
        let start = await elapsed()
        var attempts: [ScheduleAttemptDiagnostic] = []
        var attempt = 1

        func record(_ outcome: ScheduleDiagnosticOutcome, began: Duration, games: Int) async {
            let diagnostic = ScheduleAttemptDiagnostic(
                query: query, urlIndex: urlIndex, attempt: attempt, request: label, outcome: outcome,
                duration: await elapsed() - began, gameCount: games, timestamp: timestamp())
            attempts.append(diagnostic)
            await onDiagnostic(.attemptFinished(diagnostic))
        }
        func finish(_ games: [Game]?, _ outcome: ScheduleDiagnosticOutcome) async -> URLLoad {
            URLLoad(games: games, outcome: outcome, attempts: attempts, start: start, end: await elapsed())
        }

        while true {
            if Task.isCancelled { return await finish(nil, .cancelled) }
            let began = await elapsed()
            switch await request(url, loader: loader) {
            case .failure(let outcome, let transient):
                await record(outcome, began: began, games: 0)
                guard transient, attempt < maxAttempts else { return await finish(nil, outcome) }
                do {
                    try Task.checkCancellation()
                    await onDiagnostic(.retryScheduled(query: query, urlIndex: urlIndex, timestamp: timestamp()))
                    try await sleep(retryDelay)
                } catch { return await finish(nil, .cancelled) }
                if Task.isCancelled { return await finish(nil, .cancelled) }
                attempt += 1
            case .body(let data):
                if Task.isCancelled {
                    await record(.cancelled, began: began, games: 0)
                    return await finish(nil, .cancelled)
                }
                let games: [Game]
                do {
                    switch query.endpoint {
                    case .header: games = try ESPNHeaderDecoder.decode(data)
                    case .siteScoreboard: games = try ESPNScoreboardDecoder.decode(data, sport: query.sport)
                    case .personalized: games = try ESPNPersonalizedDecoder.decode(data, sport: query.sport)
                    }
                } catch {
                    await record(.decode, began: began, games: 0)
                    return await finish(nil, .decode)
                }
                if Task.isCancelled {
                    await record(.cancelled, began: began, games: 0)
                    return await finish(nil, .cancelled)
                }
                await record(.ok, began: began, games: games.count)
                return await finish(games, .ok)
            }
        }
    }

    private static func request(_ url: URL, loader: any HTTPDataLoading) async -> Attempt {
        do {
            let (data, http) = try await loader.data(for: .spotter(url, timeout: requestTimeout))
            if Task.isCancelled { return .failure(.cancelled, transient: false) }
            switch http.statusCode {
            case 200: return .body(data)
            case 500...599: return .failure(.httpStatus(http.statusCode), transient: true)
            default: return .failure(.httpStatus(http.statusCode), transient: false)
            }
        } catch {
            if Task.isCancelled || error is CancellationError { return .failure(.cancelled, transient: false) }
            let ns = error as NSError
            guard ns.domain == NSURLErrorDomain else { return .failure(.network, transient: false) }
            switch ns.code {
            case NSURLErrorTimedOut: return .failure(.timeout, transient: true)
            case NSURLErrorCancelled: return .failure(.cancelled, transient: false)
            default: return .failure(.network, transient: false)
            }
        }
    }
}
