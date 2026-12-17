import Foundation
import SpotterModels
import SpotterNetworking

public actor ESPNScheduleClient {
    private let loader: any HTTPDataLoading
    /// #12: concurrent identical-URL loads share one transport attempt (see InFlightRequestCoalescer).
    private let inFlightRequests = InFlightRequestCoalescer()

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
            elapsed: elapsed, coalescer: inFlightRequests, onDiagnostic: onDiagnostic, onQueryResult: onQueryResult)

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
                elapsed: elapsed, coalescer: inFlightRequests, onDiagnostic: onDiagnostic, onQueryResult: { query, games in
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

    // MARK: - Targeted fetch (#07)

    /// Executes a `ScheduleRequestPlanner` plan for targeted live polls.
    ///
    /// Phase S runs one request per unique planner key (explicit planner URLs, adjacent dates
    /// already bounded by the planner) concurrently with phase U, the original poll queries for
    /// targets the planner did not place. Each completed site request publishes through
    /// `onQueryResult` immediately, without waiting for slower peers. A decoded game for a
    /// targeted ID is delivered only when it validates against the cached copy by the #04 merge
    /// (event/league/participants/usable status; unchanged valid data validates) — or, with no
    /// cached copy, when it matches the expected league with a usable status. Non-target slate
    /// games pass through, preserving poll append behaviour; partial site data is never a full
    /// replacement.
    ///
    /// Still-uncovered planned targets then run at most one original poll-query fallback per
    /// shared query (phase F), under the existing retry/timeout rules and never recursively.
    /// A target is fallback-eligible when any covering site leg decoded (absent/invalid data),
    /// failed to decode, timed out, or returned a non-429 HTTP failure; 429, offline/network
    /// and cancellation never fall back. Fallback deliveries exclude IDs already delivered by
    /// earlier phases, so a fallback can never overwrite a covered (or already-delivered) game
    /// in a callback or in the final batch, where phase order S-U-F-P is first-wins. Phase P
    /// preserves the existing personalized fallback for failed slug-less header queries from
    /// phases U/F, separately and once per sport. Diagnostics rows are enriched here with
    /// per-leg matched/missing/failed target counts; labels stay redacted canonical forms.
    ///
    /// Request budget per refresh: site URLs = `plan.requests.count`, unplanned poll URLs and
    /// fallback URLs as `ScheduleRequestBuilder` fans their queries out, personalized = one
    /// URL per failed slug-less sport — each URL under the unchanged retry policy (at most two
    /// attempts, only 5xx/timeout retried).
    public func fetchTargeted(
        plan: ScheduleRequestPlan, cachedGames: [Game], now: Date, calendar: Calendar,
        onDiagnostic: @escaping @Sendable (ScheduleFetchEvent) async -> Void = { _ in },
        onQueryResult: @escaping @Sendable (LeagueQuery, [Game]) async -> Void = { _, _ in },
        kind: ScheduleFetchKind = .poll
    ) async -> ScheduleFetchResult {
        let loader = loader
        let sleep = sleep
        let timestamp = timestamp
        let elapsed = elapsed
        let coalescer = inFlightRequests
        let startedAt = timestamp()
        let fetchStart = await elapsed()

        let cachedByID = Dictionary(cachedGames.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let plannedIDs = Set(plan.requests.flatMap(\.eventIDs))
        let targetIDs = plannedIDs.union(plan.fallbackQueriesByEventID.keys)
        let expectedByID = Self.expectations(plan: plan)

        async let sitePhase = Self.runSitePhase(
            plan.requests, cachedByID: cachedByID, expectedByID: expectedByID, targetIDs: targetIDs,
            loader: loader, sleep: sleep, timestamp: timestamp, elapsed: elapsed, coalescer: coalescer,
            onDiagnostic: onDiagnostic, onQueryResult: onQueryResult)
        let unplannedByQuery = Self.groupByQuery(
            targetIDs.filter { !plannedIDs.contains($0) }, plan: plan)
        let unplannedQueries = unplannedByQuery.keys.sorted {
            Self.targetedSortKey($0) < Self.targetedSortKey($1)
        }
        async let unplannedPhase = Self.runTargetedQueryPhase(
            unplannedQueries, targetSetsByQuery: unplannedByQuery, excludedIDs: [],
            cachedByID: cachedByID, expectedByID: expectedByID, targetIDs: targetIDs,
            now: now, calendar: calendar, loader: loader, sleep: sleep, timestamp: timestamp,
            elapsed: elapsed, coalescer: coalescer, onDiagnostic: onDiagnostic, onQueryResult: onQueryResult)
        let site = await sitePhase
        let unplanned = await unplannedPhase

        let siteGames = plan.requests.indices.map { site.loads[$0]?.games ?? [] }
        let unplannedGames = Self.phaseGames(unplanned.loads)
        var coveredIDs = Self.validatedTargetIDs(
            siteGames + [unplannedGames], cachedByID: cachedByID, expectedByID: expectedByID,
            targetIDs: targetIDs)
        let deliveredAfterSiteUnplanned = Self.deliverableGameIDs(
            siteGames + [unplannedGames], cachedByID: cachedByID, expectedByID: expectedByID,
            targetIDs: targetIDs)

        // Phase F: one original poll query per shared fallback key, for still-uncovered
        // eligible planned targets only.
        var fallbackByQuery: [LeagueQuery: Set<String>] = [:]
        if !Task.isCancelled {
            for id in plannedIDs where !coveredIDs.contains(id) {
                guard let query = plan.fallbackQueriesByEventID[id],
                      Self.siteFallbackEligible(id, requests: plan.requests, loads: site.loads)
                else { continue }
                fallbackByQuery[query, default: []].insert(id)
            }
        }
        let fallbackQueries = fallbackByQuery.keys.sorted {
            Self.targetedSortKey($0) < Self.targetedSortKey($1)
        }
        let emptyPhase: (loads: [Key: URLLoad], diagnostics: [ScheduleQueryDiagnostic?]) = ([:], [])
        let fallback = (!Task.isCancelled && !fallbackQueries.isEmpty)
            ? await Self.runTargetedQueryPhase(
                fallbackQueries, targetSetsByQuery: fallbackByQuery,
                excludedIDs: deliveredAfterSiteUnplanned,
                cachedByID: cachedByID, expectedByID: expectedByID, targetIDs: targetIDs,
                now: now, calendar: calendar, loader: loader, sleep: sleep, timestamp: timestamp,
                elapsed: elapsed, coalescer: coalescer, onDiagnostic: onDiagnostic, onQueryResult: onQueryResult)
            : emptyPhase
        coveredIDs.formUnion(Self.validatedTargetIDs(
            [Self.phaseGames(fallback.loads)], cachedByID: cachedByID,
            expectedByID: expectedByID, targetIDs: targetIDs))

        // Phase P: the existing personalized fallback, preserved separately — once per sport
        // for a failed slug-less header query from phases U/F. Never recursive.
        var personalizedQueries: [LeagueQuery] = []
        var personalizedByQuery: [LeagueQuery: Set<String>] = [:]
        if !Task.isCancelled {
            var seenSports: Set<Sport> = []
            let priorPhases: [([LeagueQuery], (loads: [Key: URLLoad], diagnostics: [ScheduleQueryDiagnostic?]))] = [
                (unplannedQueries, unplanned), (fallbackQueries, fallback),
            ]
            for (queries, phase) in priorPhases {
                for (index, query) in queries.enumerated()
                where query.endpoint == .header && query.leagueSlug == nil && !seenSports.contains(query.sport) {
                    let failed = phase.loads.contains { $0.key.query == index && $0.value.games == nil }
                    guard failed, phase.diagnostics[index]?.outcome != .cancelled else { continue }
                    seenSports.insert(query.sport)
                    let personalized = LeagueQuery(
                        sport: query.sport, leagueSlug: nil, endpoint: .personalized, dates: .range)
                    personalizedQueries.append(personalized)
                    personalizedByQuery[personalized] = Set(targetIDs.filter { id in
                        !coveredIDs.contains(id)
                            && plan.fallbackQueriesByEventID[id]?.sport == query.sport
                            && plan.fallbackQueriesByEventID[id]?.leagueSlug == nil
                            && plan.fallbackQueriesByEventID[id]?.endpoint == .header
                    })
                }
            }
        }
        let deliveredBeforePersonalized = deliveredAfterSiteUnplanned.union(Self.deliverableGameIDs(
            [Self.phaseGames(fallback.loads)], cachedByID: cachedByID,
            expectedByID: expectedByID, targetIDs: targetIDs))
        let personalized = (!Task.isCancelled && !personalizedQueries.isEmpty)
            ? await Self.runTargetedQueryPhase(
                personalizedQueries, targetSetsByQuery: personalizedByQuery,
                excludedIDs: deliveredBeforePersonalized,
                cachedByID: cachedByID, expectedByID: expectedByID, targetIDs: targetIDs,
                now: now, calendar: calendar, loader: loader, sleep: sleep, timestamp: timestamp,
                elapsed: elapsed, coalescer: coalescer, onDiagnostic: onDiagnostic, onQueryResult: onQueryResult)
            : emptyPhase

        // Final batch: phase order S-U-F-P, first deliverable occurrence of an id wins.
        var merged: [Game] = []
        var seen: Set<String> = []
        func appendDeliverable(_ games: [Game]) {
            for game in Self.deliverableGames(
                games, targetIDs: targetIDs, cachedByID: cachedByID, expectedByID: expectedByID
            ) where seen.insert(game.id).inserted {
                merged.append(game)
            }
        }
        for games in siteGames { appendDeliverable(games) }
        appendDeliverable(unplannedGames)
        appendDeliverable(Self.phaseGames(fallback.loads))
        appendDeliverable(Self.phaseGames(personalized.loads))
        merged.sort { $0.startDate < $1.startDate }

        var failedQueries: [LeagueQuery] = []
        for (index, request) in plan.requests.enumerated() where site.loads[index]?.games == nil {
            failedQueries.append(LeagueCatalog.siteScoreboardQuery(sport: request.sport, slug: request.leagueSlug))
        }
        for (index, query) in unplannedQueries.enumerated() where unplanned.diagnostics[index]?.outcome != .ok {
            failedQueries.append(query)
        }
        let report = ScheduleFetchReport(
            queries: site.diagnostics + unplanned.diagnostics.compactMap { $0 }
                + fallback.diagnostics.compactMap { $0 } + personalized.diagnostics.compactMap { $0 },
            timestamp: timestamp(), duration: await elapsed() - fetchStart, kind: kind,
            startedAt: startedAt)
        return ScheduleFetchResult(
            games: merged, failedQueries: failedQueries,
            attemptedQueryCount: plan.requests.count + unplannedQueries.count, report: report)
    }

    private struct TargetExpectation: Sendable {
        let sport: Sport
        let slug: String?
    }

    private static func expectations(plan: ScheduleRequestPlan) -> [String: TargetExpectation] {
        var expectedByID: [String: TargetExpectation] = [:]
        for request in plan.requests {
            for id in request.eventIDs {
                expectedByID[id] = TargetExpectation(sport: request.sport, slug: request.leagueSlug)
            }
        }
        for (id, query) in plan.fallbackQueriesByEventID where expectedByID[id] == nil {
            expectedByID[id] = TargetExpectation(sport: query.sport, slug: query.leagueSlug)
        }
        return expectedByID
    }

    /// Whether a decoded game validly covers its target: by the #04 merge against the cached
    /// copy when one exists, else by expected league plus a usable status and distinct teams.
    private static func validates(
        _ game: Game, cachedByID: [String: Game], expected: TargetExpectation?
    ) -> Bool {
        if let cached = cachedByID[game.id] {
            return ScheduleMerge.mergingLiveUpdate(cached: cached, incoming: game) != nil
        }
        guard let expected else { return false }
        return game.league.sport == expected.sport
            && (expected.slug == nil || game.league.slug == expected.slug)
            && game.status.state != .unknown
            && game.home.key != game.away.key
    }

    /// Games fit to deliver/merge: targeted games only when they validate, slate games always;
    /// first occurrence of an id within the list wins.
    private static func deliverableGames(
        _ games: [Game], targetIDs: Set<String>, cachedByID: [String: Game],
        expectedByID: [String: TargetExpectation]
    ) -> [Game] {
        var seen: Set<String> = []
        var out: [Game] = []
        for game in games where seen.insert(game.id).inserted {
            if targetIDs.contains(game.id),
               !validates(game, cachedByID: cachedByID, expected: expectedByID[game.id]) { continue }
            out.append(game)
        }
        return out
    }

    private static func validatedTargetIDs(
        _ lists: [[Game]], cachedByID: [String: Game],
        expectedByID: [String: TargetExpectation], targetIDs: Set<String>
    ) -> Set<String> {
        var out: Set<String> = []
        for games in lists {
            for game in games where targetIDs.contains(game.id)
                && validates(game, cachedByID: cachedByID, expected: expectedByID[game.id]) {
                out.insert(game.id)
            }
        }
        return out
    }

    private static func deliverableGameIDs(
        _ lists: [[Game]], cachedByID: [String: Game],
        expectedByID: [String: TargetExpectation], targetIDs: Set<String>
    ) -> Set<String> {
        Set(lists.flatMap {
            deliverableGames($0, targetIDs: targetIDs, cachedByID: cachedByID, expectedByID: expectedByID)
                .map(\.id)
        })
    }

    private static func phaseGames(_ loads: [Key: URLLoad]) -> [Game] {
        loads.keys.sorted { ($0.query, $0.url) < ($1.query, $1.url) }
            .flatMap { loads[$0]?.games ?? [] }
    }

    private static func enrichTargetCounts(
        _ diagnostic: ScheduleQueryDiagnostic, targetIDs: Set<String>, matched: Set<String>
    ) -> ScheduleQueryDiagnostic {
        let matchedCount = targetIDs.intersection(matched).count
        let unmatched = targetIDs.count - matchedCount
        let succeeded = diagnostic.hasSuccessfulLeg
        return diagnostic.enriched(
            matched: matchedCount, missing: succeeded ? unmatched : 0,
            failed: succeeded ? 0 : unmatched, publishedAt: nil)
    }

    private static func targetedSortKey(_ query: LeagueQuery) -> (String, String, Int, Int, String) {
        (
            query.sport.rawValue, query.leagueSlug ?? "",
            query.endpoint == .header ? 0 : query.endpoint == .siteScoreboard ? 1 : 2,
            query.dates == .range ? 0 : 1, query.groups ?? "")
    }

    private static func groupByQuery(
        _ ids: some Collection<String>, plan: ScheduleRequestPlan
    ) -> [LeagueQuery: Set<String>] {
        var out: [LeagueQuery: Set<String>] = [:]
        for id in ids {
            if let query = plan.fallbackQueriesByEventID[id] { out[query, default: []].insert(id) }
        }
        return out
    }

    /// Whether any covering site leg permits the bounded fallback for this target. Decoded-
    /// but-invalid/absent, decode failures, timeouts and non-429 HTTP failures permit one
    /// fallback; 429, offline/network and cancellation do not.
    private static func siteFallbackEligible(
        _ id: String, requests: [ScheduleRequestPlan.Request], loads: [Int: URLLoad]
    ) -> Bool {
        guard !Task.isCancelled else { return false }
        let legs = requests.enumerated().filter { $0.element.eventIDs.contains(id) }.map { loads[$0.offset] }
        if legs.isEmpty { return true }
        return legs.contains { leg in
            guard let leg else { return true }
            if leg.games != nil { return true }
            switch leg.outcome {
            case .ok, .decode, .timeout: return true
            case .httpStatus(let code): return code != 429
            case .network, .cancelled: return false
            }
        }
    }

    /// Phase S: one task per planner request; each publishes as it completes.
    private static func runSitePhase(
        _ requests: [ScheduleRequestPlan.Request], cachedByID: [String: Game],
        expectedByID: [String: TargetExpectation], targetIDs: Set<String>,
        loader: any HTTPDataLoading, sleep: @escaping @Sendable (Duration) async throws -> Void,
        timestamp: @escaping @Sendable () -> Date, elapsed: @escaping @Sendable () async -> Duration,
        coalescer: InFlightRequestCoalescer,
        onDiagnostic: @escaping @Sendable (ScheduleFetchEvent) async -> Void,
        onQueryResult: @escaping @Sendable (LeagueQuery, [Game]) async -> Void
    ) async -> (loads: [Int: URLLoad], diagnostics: [ScheduleQueryDiagnostic]) {
        await withTaskGroup(of: (Int, URLLoad).self) { group in
            for (index, request) in requests.enumerated() {
                group.addTask {
                    let load = await Self.load(
                        request.url, urlIndex: 0,
                        query: LeagueCatalog.siteScoreboardQuery(sport: request.sport, slug: request.leagueSlug),
                        loader: loader, sleep: sleep, timestamp: timestamp, elapsed: elapsed, coalescer: coalescer,
                        onDiagnostic: onDiagnostic)
                    return (index, load)
                }
            }
            var loads: [Int: URLLoad] = [:]
            var diagnostics: [Int: ScheduleQueryDiagnostic] = [:]
            for await (index, load) in group {
                loads[index] = load
                let request = requests[index]
                let query = LeagueCatalog.siteScoreboardQuery(sport: request.sport, slug: request.leagueSlug)
                let deliverable = Self.deliverableGames(
                    load.games ?? [], targetIDs: targetIDs, cachedByID: cachedByID,
                    expectedByID: expectedByID)
                let diagnostic = Self.enrichTargetCounts(
                    Self.summarize(query, loads: [load], completedAt: timestamp()),
                    targetIDs: Set(request.eventIDs),
                    matched: Set(deliverable.map(\.id)).intersection(request.eventIDs))
                diagnostics[index] = diagnostic
                await onQueryResult(query, deliverable)
                await onDiagnostic(.queryFinished(diagnostic))
            }
            return (
                loads,
                requests.indices.map { index in
                    diagnostics[index]
                        ?? Self.summarize(
                            LeagueCatalog.siteScoreboardQuery(
                                sport: requests[index].sport, slug: requests[index].leagueSlug),
                            loads: [], completedAt: timestamp())
                })
        }
    }

    /// Phases U/F/P: ordinary builder queries through `runPhase`, with targeted delivery
    /// filtering, earlier-phase ID exclusion, and per-query matched-count enrichment.
    private static func runTargetedQueryPhase(
        _ queries: [LeagueQuery], targetSetsByQuery: [LeagueQuery: Set<String>],
        excludedIDs: Set<String>, cachedByID: [String: Game],
        expectedByID: [String: TargetExpectation], targetIDs: Set<String>,
        now: Date, calendar: Calendar, loader: any HTTPDataLoading,
        sleep: @escaping @Sendable (Duration) async throws -> Void,
        timestamp: @escaping @Sendable () -> Date, elapsed: @escaping @Sendable () async -> Duration,
        coalescer: InFlightRequestCoalescer,
        onDiagnostic: @escaping @Sendable (ScheduleFetchEvent) async -> Void,
        onQueryResult: @escaping @Sendable (LeagueQuery, [Game]) async -> Void
    ) async -> (loads: [Key: URLLoad], diagnostics: [ScheduleQueryDiagnostic?]) {
        let box = TargetedMatchBox()
        let result = await runPhase(
            queries, now: now, calendar: calendar, loader: loader, sleep: sleep,
            timestamp: timestamp, elapsed: elapsed, coalescer: coalescer,
            onDiagnostic: { event in
                if case .queryFinished(let diagnostic) = event,
                   let targets = targetSetsByQuery[diagnostic.query] {
                    let matched = await box.matched(diagnostic.query)
                    await onDiagnostic(.queryFinished(
                        Self.enrichTargetCounts(diagnostic, targetIDs: targets, matched: matched)))
                } else {
                    await onDiagnostic(event)
                }
            },
            onQueryResult: { query, games in
                let filtered = Self.deliverableGames(
                    games, targetIDs: targetIDs, cachedByID: cachedByID, expectedByID: expectedByID
                ).filter { !excludedIDs.contains($0.id) }
                if let targets = targetSetsByQuery[query] {
                    await box.record(query, ids: Set(filtered.map(\.id)).intersection(targets))
                }
                await onQueryResult(query, filtered)
            })
        var diagnostics = result.diagnostics
        for (index, query) in queries.enumerated() {
            if let targets = targetSetsByQuery[query], let diagnostic = diagnostics[index] {
                diagnostics[index] = Self.enrichTargetCounts(
                    diagnostic, targetIDs: targets, matched: await box.matched(query))
            }
        }
        return (result.loads, diagnostics)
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
        coalescer: InFlightRequestCoalescer,
        onDiagnostic: @escaping @Sendable (ScheduleFetchEvent) async -> Void,
        onQueryResult: @escaping @Sendable (LeagueQuery, [Game]) async -> Void
    ) async -> (loads: [Key: URLLoad], diagnostics: [ScheduleQueryDiagnostic?]) {
        let jobs = queries.enumerated().map { index, query in
            QueryJob(query: query, urls: ScheduleRequestBuilder.urls(for: query, now: now, calendar: calendar))
        }
        return await runJobs(
            jobs, loader: loader, sleep: sleep, timestamp: timestamp, elapsed: elapsed, coalescer: coalescer,
            onDiagnostic: onDiagnostic, onQueryResult: onQueryResult)
    }

    /// One diagnostic row's worth of explicit URLs. Targeted site requests enter here with
    /// planner-built URLs; ordinary queries enter through `runPhase` (builder-built URLs).
    private struct QueryJob {
        let query: LeagueQuery
        let urls: [URL]
    }

    private static func runJobs(
        _ jobs: [QueryJob], loader: any HTTPDataLoading,
        sleep: @escaping @Sendable (Duration) async throws -> Void, timestamp: @escaping @Sendable () -> Date,
        elapsed: @escaping @Sendable () async -> Duration,
        coalescer: InFlightRequestCoalescer,
        onDiagnostic: @escaping @Sendable (ScheduleFetchEvent) async -> Void,
        onQueryResult: @escaping @Sendable (LeagueQuery, [Game]) async -> Void
    ) async -> (loads: [Key: URLLoad], diagnostics: [ScheduleQueryDiagnostic?]) {
        let queries = jobs.map(\.query)
        let plans = jobs.map(\.urls)
        return await withTaskGroup(of: (Key, URLLoad).self) { group in
            var pending = plans.map(\.count)
            var loads: [Key: URLLoad] = [:]
            var diagnostics: [ScheduleQueryDiagnostic?] = Array(repeating: nil, count: queries.count)
            for (index, query) in queries.enumerated() {
                for (urlIndex, url) in plans[index].enumerated() {
                    group.addTask {
                        let load = await Self.load(
                            url, urlIndex: urlIndex, query: query, loader: loader, sleep: sleep,
                            timestamp: timestamp, elapsed: elapsed, coalescer: coalescer, onDiagnostic: onDiagnostic)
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
        coalescer: InFlightRequestCoalescer,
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
            switch await coalescer.attempt(for: url) { await Self.request(url, loader: loader) } {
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

    /// #12 point 5: in-flight coalescing of identical-URL transport attempts.
    ///
    /// Discovery and a hero poll can need the identical URL at the same moment (e.g. the
    /// per-day tennis query, or a college-football site date). Exactly one HTTP attempt
    /// then serves both consumers; each still decodes the shared body with its own query
    /// and records its own attempt diagnostics in `load`. The shared task is unstructured
    /// on purpose: cancelling one consumer does not cancel it (the cancelled consumer
    /// discards the result via its `Task.isCancelled` checks in `load`), so the surviving
    /// consumer still receives the response. Sharing covers one concurrent attempt only --
    /// a consumer that retries after a transient failure makes a fresh attempt once the
    /// shared one has finished and been removed. Entries are removed by token when the
    /// shared attempt completes, so sequential (non-concurrent) loads are never coalesced.
    private actor InFlightRequestCoalescer {
        private var inFlight: [String: (token: UUID, task: Task<Attempt, Never>)] = [:]

        func attempt(for url: URL, make: @escaping @Sendable () async -> Attempt) async -> Attempt {
            let key = url.absoluteString
            if let existing = inFlight[key] {
                let attempt = await existing.task.value
                removeIfCurrent(key, token: existing.token)
                return attempt
            }
            let token = UUID()
            let task = Task { await make() }
            inFlight[key] = (token, task)
            let attempt = await task.value
            removeIfCurrent(key, token: token)
            return attempt
        }

        private func removeIfCurrent(_ key: String, token: UUID) {
            if inFlight[key]?.token == token { inFlight.removeValue(forKey: key) }
        }
    }
}

/// Per-query validated-target matches collected from targeted deliveries, used to enrich
/// diagnostics before each `queryFinished` event and in the final report.
private actor TargetedMatchBox {
    private var matchedByQuery: [LeagueQuery: Set<String>] = [:]

    func record(_ query: LeagueQuery, ids: Set<String>) {
        matchedByQuery[query, default: []].formUnion(ids)
    }

    func matched(_ query: LeagueQuery) -> Set<String> {
        matchedByQuery[query] ?? []
    }
}
