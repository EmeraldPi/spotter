import ESPNClient
import Foundation
import SpotterModels
import SpotterNetworking
import Testing
@testable import Spotter

/// Offline loader: the first matching rule answers; nothing else is ever reachable.
private actor RoutingLoader: HTTPDataLoading {
    enum Reply: Sendable {
        case status(Int)
        case body(String)
        case failure(URLError)
    }

    private var rules: [(String, Reply)]
    private(set) var requests: [String] = []

    init(_ rules: [(String, Reply)]) { self.rules = rules }

    func setRules(_ rules: [(String, Reply)]) { self.rules = rules }

    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let address = request.url?.absoluteString ?? ""
        requests.append(address)
        guard let reply = rules.first(where: { address.contains($0.0) })?.1 else { throw URLError(.badURL) }
        switch reply {
        case .failure(let error): throw error
        case .status(let code):
            return (Data(), HTTPURLResponse(url: request.url!, statusCode: code, httpVersion: nil, headerFields: nil)!)
        case .body(let text):
            return (Data(text.utf8), HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }
    }

    func bytes(for request: URLRequest) async throws -> (HTTPByteStream, HTTPURLResponse) {
        throw URLError(.unsupportedURL)
    }
}

@MainActor
struct DiscoveryFallbackStoreTests {
    private static let personalizedSoccer = """
        {"sports":[{"slug":"soccer","leagues":[{"slug":"eng.1","name":"English Premier League","abbreviation":"EPL","events":[
        {"id":"9002","date":"2026-11-22T17:30:00Z","name":"Rivermouth at Oakfield","shortName":"RIV @ OAK","status":"in",
         "fullStatus":{"type":{"state":"in","shortDetail":"67'","detail":"67' - 2nd Half"}},
         "competitors":[{"id":"21","homeAway":"away","displayName":"Rivermouth","abbreviation":"RIV","score":"1"},
                        {"id":"22","homeAway":"home","displayName":"Oakfield Town","abbreviation":"OAK","score":"2"}]}]}]}]}
        """

    private static let sentinels = ["SENTINEL_PW", "SENTINEL_TOKEN", "SENTINEL_DESC", "SENTINEL_USER", "SENTINEL_HOST"]

    private func soccerRules(fallback: RoutingLoader.Reply) -> [(String, RoutingLoader.Reply)] {
        [
            ("personalized/v2/scoreboard/header?sport=soccer", fallback),
            ("apis/v2/scoreboard/header?sport=soccer", .status(502)),
            ("apis/site/v2", .body(#"{"events":[],"leagues":[{"slug":"college-football","name":"College Football"}]}"#)),
            ("espn.com", .body(#"{"sports":[]}"#)),
        ]
    }

    private func store(_ loader: RoutingLoader, games: [Game] = []) -> ScheduleStore {
        ScheduleStore(
            previewGames: games, client: ESPNScheduleClient(loader: loader, sleep: { _ in }), sleep: { _ in })
    }

    private func cachedSoccer(id: String, name: String) -> Game {
        let base = PreviewData.games.first { $0.league.sport == .soccer }!
        return Game(
            id: id, league: base.league, startDate: base.startDate, name: name, shortName: name, status: base.status,
            away: base.away, home: base.home, broadcasts: [])
    }

    private func visibleStrings(_ store: ScheduleStore) -> [String] {
        let locale = Locale(identifier: "en_US")
        let zone = TimeZone(identifier: "UTC")!
        var strings: [String] = []
        if let report = store.lastFetchReport {
            for row in ScheduleDiagnosticsPresentation.rows(for: report, locale: locale, timeZone: zone) {
                strings.append(row.title)
                strings += row.details
            }
            strings.append(String(describing: report))
            strings.append(String(reflecting: report))
        }
        for entry in store.diagnosticLogEntries {
            strings.append(ScheduleDiagnosticsPresentation.logLine(for: entry, locale: locale, timeZone: zone))
            strings.append(ScheduleDiagnosticsPresentation.logTimestamp(for: entry, locale: locale, timeZone: zone))
            strings.append(String(reflecting: entry))
        }
        return strings
    }

    @Test func fallbackGamesPublishOnFullRefresh() async throws {
        let loader = RoutingLoader(soccerRules(fallback: .body(Self.personalizedSoccer)))
        let store = store(
            loader, games: [cachedSoccer(id: "9002", name: "OLD COPY"), cachedSoccer(id: "cached-only", name: "KEPT")])
        await store.refresh()
        #expect(store.games.first { $0.id == "9002" }?.name == "Rivermouth at Oakfield")
        #expect(store.games.contains { $0.id == "cached-only" })
        #expect(store.games.filter { $0.id == "9002" }.count == 1)
    }

    @Test func bannerUnchangedAfterRecovery() async throws {
        let loader = RoutingLoader(soccerRules(fallback: .body(Self.personalizedSoccer)))
        let store = store(loader, games: [cachedSoccer(id: "cached-only", name: "KEPT")])
        await store.refresh()
        #expect(store.refreshProblem == "Some leagues couldn't load.")
        #expect(store.games.contains { $0.id == "9002" })
    }

    @Test func personalizedLegDistinctInSummaryLog() async throws {
        let loader = RoutingLoader(soccerRules(fallback: .body(Self.personalizedSoccer)))
        let store = store(loader)
        #expect(store.verboseRequestLogging == false)
        await store.refresh()
        let locale = Locale(identifier: "en_US")
        let lines = store.diagnosticLogEntries.map {
            ScheduleDiagnosticsPresentation.logLine(for: $0, locale: locale, timeZone: .gmt)
        }
        let soccerLines = lines.filter { $0.hasPrefix("Soccer / All leagues") }
        #expect(soccerLines.count == 2)
        #expect(Set(soccerLines).count == 2)
        #expect(soccerLines.filter { $0.contains("Personalized fallback") }.count == 1)
        let primary = try #require(soccerLines.first { !$0.contains("Personalized fallback") })
        #expect(primary.contains("HTTP 502"))
        // Existing lines keep their exact shape (no endpoint name).
        #expect(!lines.filter { !$0.contains("Personalized fallback") }.contains { $0.contains("Header") })
    }

    @Test func sustainedOutageKeepsBannerAndGamesAcrossRefreshes() async throws {
        let loader = RoutingLoader(soccerRules(fallback: .body(Self.personalizedSoccer)))
        let store = store(loader)
        await store.refresh()
        #expect(store.refreshProblem == "Some leagues couldn't load.")
        #expect(store.games.contains { $0.id == "9002" })

        await loader.setRules([("espn.com", .status(502))])
        await store.refresh()
        #expect(store.refreshProblem?.hasPrefix("Couldn't reach ESPN. Showing schedule from") == true)
        #expect(store.games.contains { $0.id == "9002" })

        await loader.setRules([
            ("apis/site/v2", .body(#"{"events":[],"leagues":[{"slug":"college-football","name":"College Football"}]}"#)),
            ("espn.com", .body(#"{"sports":[]}"#)),
        ])
        await store.refresh()
        #expect(store.refreshProblem == nil)
        let report = try #require(store.lastFetchReport)
        #expect(!report.queries.contains { $0.query.endpoint == .personalized })
    }

    @Test func totalOutageReportShowsBothLegsWithRedactedLabels() async throws {
        let loader = RoutingLoader([("espn.com", .status(502))])
        let store = store(loader)
        store.setVerboseRequestLogging(true)
        await store.refresh()
        let report = try #require(store.lastFetchReport)
        #expect(report.queries.count == LeagueCatalog.defaultQueries.count + 5)
        let personalized = report.queries.filter { $0.query.endpoint == .personalized }
        #expect(personalized.count == 5)

        let rows = ScheduleDiagnosticsPresentation.rows(for: report, locale: Locale(identifier: "en_US"), timeZone: .gmt)
        #expect(rows.count == report.queries.count)
        #expect(rows.filter { ([$0.title] + $0.details).contains { $0.contains("Personalized fallback") } }.count == 5)

        let attempts = personalized.flatMap(\.attempts)
        #expect(!attempts.isEmpty)
        for attempt in attempts {
            let text = try #require(attempt.request?.text)
            #expect(text.contains("/apis/personalized/v2/scoreboard/header?sport="))
            #expect(!text.contains("league="))
        }
        #expect(store.refreshProblem?.hasPrefix("Couldn't reach ESPN.") == true)
    }

    @Test func repeatedOutageRefreshesKeepLogBoundedAndNewestFirst() async throws {
        let loader = RoutingLoader([("espn.com", .status(502))])
        let store = store(loader)
        #expect(store.verboseRequestLogging == false)
        for _ in 0..<13 { await store.refresh() }
        #expect(store.diagnosticLogEntries.count == 200)
        let lines = store.diagnosticLogEntries.prefix(5).map {
            ScheduleDiagnosticsPresentation.logLine(for: $0, locale: Locale(identifier: "en_US"), timeZone: .gmt)
        }
        #expect(lines.count == 5)
        for line in lines { #expect(line.contains("Personalized fallback")) }
    }

    @Test func presenterNamesPersonalizedEndpointOnlyInRowsAndFallbackLine() {
        #expect(ScheduleDiagnosticsPresentation.endpointName(.personalized) == "Personalized fallback")
        let query = LeagueQuery(sport: .soccer, leagueSlug: nil, endpoint: .personalized)
        let diagnostic = ScheduleQueryDiagnostic(
            query: query, outcome: .ok, attemptsUsed: 1, requestCount: 1, duration: .seconds(1), gameCount: 4,
            timestamp: .now, attempts: [])
        let line = ScheduleDiagnosticsPresentation.logLine(
            for: ScheduleDiagnosticLogEntry(event: .queryFinished(diagnostic)), locale: Locale(identifier: "en_US"),
            timeZone: .gmt)
        #expect(line == "Soccer / All leagues · Personalized fallback · OK · Games: 4 · Attempts per URL: 1 · 1 sec")
    }

    @Test func personalizedSecretsNeverReachPresenter() async throws {
        // 1) Real fetch: every failing request carries a planted address in its error.
        let address = URL(
            string: "https://SENTINEL_USER:SENTINEL_PW@SENTINEL_HOST.example/live/SENTINEL_USER/SENTINEL_PW/1.ts?token=SENTINEL_TOKEN")!
        let failure = URLError(
            .notConnectedToInternet,
            userInfo: [NSURLErrorFailingURLErrorKey: address, NSLocalizedDescriptionKey: "SENTINEL_DESC \(address.absoluteString)"])
        let loader = RoutingLoader([("espn.com", .failure(failure))])
        let live = store(loader)
        live.setVerboseRequestLogging(true)
        await live.refresh()
        let report = try #require(live.lastFetchReport)
        #expect(report.queries.contains { $0.query.endpoint == .personalized })
        #expect(live.diagnosticLogEntries.contains { $0.isRequestDetail })
        for text in visibleStrings(live) { for sentinel in Self.sentinels { #expect(!text.contains(sentinel)) } }

        // 2) Hostile personalized-shaped addresses through label -> store log -> presenter.
        let query = LeagueQuery(sport: .soccer, leagueSlug: nil, endpoint: .personalized)
        let hostile = [
            "https://SENTINEL_USER:SENTINEL_PW@site.api.espn.com/apis/personalized/v2/scoreboard/header?sport=soccer&dates=20261116-20261119&limit=500",
            "https://site.api.espn.com/apis/personalized/v2/scoreboard/header/SENTINEL_TOKEN?sport=soccer&dates=20261116-20261119&limit=500",
            "https://site.api.espn.com/apis/personalized/v2/scoreboard/header?sport=soccer&dates=SENTINEL_TOKEN&limit=500",
            "https://site.api.espn.com/apis/personalized/v2/scoreboard/header?sport=soccer&dates=20261116-20261119&limit=500&token=SENTINEL_TOKEN&password=SENTINEL_PW",
            "https://SENTINEL_HOST.example/apis/personalized/v2/scoreboard/header?sport=soccer&dates=20261116-20261119&limit=500",
        ]
        let attempts = hostile.map { string in
            ScheduleAttemptDiagnostic(
                query: query, urlIndex: 0, attempt: 1, request: ScheduleRequestLabel(url: URL(string: string)!, query: query),
                outcome: .network, duration: .seconds(1), gameCount: 0, timestamp: .now)
        }
        // The first three and the last are rejected; the parameter-stuffed one keeps only canonical fields.
        #expect(attempts.map { $0.request == nil } == [true, true, true, false, true])
        let seeded = ScheduleStore(previewGames: [])
        seeded.seedDiagnosticsForPreview(report: nil, events: attempts.map { .attemptFinished($0) }, verbose: true)
        let lines = seeded.diagnosticLogEntries.map {
            ScheduleDiagnosticsPresentation.logLine(for: $0, locale: Locale(identifier: "en_US"), timeZone: .gmt)
        }
        #expect(lines.count == 5)
        #expect(lines.filter { $0.hasSuffix("Request details unavailable.") }.count == 4)
        for text in visibleStrings(seeded) { for sentinel in Self.sentinels { #expect(!text.contains(sentinel)) } }
    }
}
