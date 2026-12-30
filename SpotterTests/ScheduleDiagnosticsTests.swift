import ESPNClient
import Foundation
import SpotterModels
import SpotterNetworking
import Storage
import Testing
@testable import Spotter

/// A synthetic ESPN loader whose answer is captured at request entry (so a held request keeps what it asked for),
/// which can hold requests until released, and which counts what it saw. Never touches the network.
private actor ModeLoader: HTTPDataLoading {
    enum Mode: Sendable {
        case status(Int)
        case payload(Data)
        case error(URLError)
    }

    private var mode: Mode
    private var holding = false
    /// When set, only requests whose address contains this text are held.
    private var holdMatching: String?
    private var held: [CheckedContinuation<Void, Never>] = []
    private(set) var entered = 0

    init(_ mode: Mode) { self.mode = mode }

    func setMode(_ mode: Mode) { self.mode = mode }
    func hold(matching text: String? = nil) {
        holding = true
        holdMatching = text
    }
    func stopHolding() { holding = false }
    func releaseHeld() {
        let waiting = held
        held = []
        for continuation in waiting { continuation.resume() }
    }

    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        entered += 1
        let answer = mode
        if holding, holdMatching.map({ request.url?.absoluteString.contains($0) == true }) ?? true { await withCheckedContinuation { held.append($0) } }
        let status: Int
        let body: Data
        switch answer {
        case .status(let code): (status, body) = (code, Data())
        case .payload(let data): (status, body) = (200, data)
        case .error(let error): throw error
        }
        return (body, HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
    }

    func bytes(for request: URLRequest) async throws -> (HTTPByteStream, HTTPURLResponse) {
        throw URLError(.unsupportedURL)
    }
}

@MainActor
struct ScheduleDiagnosticsTests {
    private let owner = UUID()
    /// A blanket failure also fails every slug-less discovery, each of which adds one personalized fallback row/line.
    private static let fallbackRows = 5
    private let payload = ScheduleLeaseHarness.fixture("header-nba")

    private func store(
        _ loader: ModeLoader, clock: ManualPlaybackClock = ManualPlaybackClock(),
        retrySleep: @escaping @Sendable (Duration) async throws -> Void = { _ in }
    ) -> ScheduleStore {
        ScheduleStore(
            previewGames: PreviewData.games, client: ESPNScheduleClient(loader: loader, sleep: retrySleep),
            sleep: { try await clock.sleep($0) }, elapsed: { clock.now })
    }

    private func cacheFile() -> URL {
        URL.temporaryDirectory.appending(path: "SpotterTests-\(UUID().uuidString)/schedule.json")
    }

    @Test func reportStartsNilAndIsMemoryOnly() {
        let store = ScheduleStore(previewGames: PreviewData.games)
        #expect(store.lastFetchReport == nil)
    }

    @Test func fullFailureRetainsReportWithGamesCacheAndBannerUnchanged() async throws {
        let file = cacheFile()
        let cache = JSONFileStore<ScheduleSnapshot>(fileURL: file)
        let saved = ScheduleSnapshot(fetchedAt: .now.addingTimeInterval(-3600), games: Array(PreviewData.games.prefix(2)))
        try await cache.save(saved)
        let before = try Data(contentsOf: file)
        let loader = ModeLoader(.status(404))
        let store = ScheduleStore(client: ESPNScheduleClient(loader: loader), cache: cache)
        await store.start()

        let report = try #require(store.lastFetchReport)
        #expect(report.queries.count == LeagueCatalog.defaultQueries.count + Self.fallbackRows)
        #expect(report.queries.allSatisfy { $0.outcome == .httpStatus(404) && $0.attemptsUsed == 1 })
        #expect(report.queries.prefix(LeagueCatalog.defaultQueries.count).map(\.query) == LeagueCatalog.defaultQueries)
        #expect(store.games.map(\.id) == saved.games.map(\.id))
        #expect(store.refreshProblem?.hasPrefix("Couldn't reach ESPN. Showing schedule from") == true)
        #expect(try Data(contentsOf: file) == before)
    }

    @Test func emptyLivePollFailureRetainsReportWithoutTouchingGamesOrBanner() async throws {
        let loader = ModeLoader(.status(404))
        let clock = ManualPlaybackClock()
        let store = store(loader, clock: clock)
        let games = store.games
        let revision = store.gamesRevision
        store.setLiveContentVisible(true, owner: owner)
        await clock.advance(by: 30)
        await settle(400)
        store.setLiveContentVisible(false, owner: owner)

        let report = try #require(store.lastFetchReport)
        #expect(!report.queries.isEmpty)
        #expect(report.queries.allSatisfy { $0.outcome == .httpStatus(404) })
        #expect(store.games == games)
        #expect(store.gamesRevision == revision)
        #expect(store.refreshProblem == nil)
    }

    @Test func successfulPollReplacesReportAndSnapshotStaysGamesAndFetchedAtOnly() async throws {
        let file = cacheFile()
        let loader = ModeLoader(.payload(payload))
        let store = ScheduleStore(
            client: ESPNScheduleClient(loader: loader), cache: JSONFileStore(fileURL: file))
        await store.refresh()
        let report = try #require(store.lastFetchReport)
        #expect(report.queries.filter { $0.query.endpoint == .header }.allSatisfy { $0.outcome == .ok })
        #expect(report.queries.contains { $0.outcome == .decode })  // the header payload is not a scoreboard
        #expect(report.queries.contains { $0.gameCount > 0 })
        let json = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any]
        #expect(Set(try #require(json).keys) == ["fetchedAt", "games"])
    }

    @Test func stalePollCannotReplaceNewerFullReport() async throws {
        let loader = ModeLoader(.payload(payload))
        let clock = ManualPlaybackClock()
        let store = store(loader, clock: clock)
        await loader.hold()
        store.setLiveContentVisible(true, owner: owner)
        await settle(400)
        #expect(await loader.entered > 0)  // the poll's fetch is in flight, held

        await loader.stopHolding()
        await store.refresh()  // a publishing full refresh supersedes the held poll
        let full = try #require(store.lastFetchReport)
        #expect(full.kind == .full)

        await loader.releaseHeld()
        await settle(400)
        #expect(store.lastDiscardedPollReason == .supersededByFullRefresh)
        store.setLiveContentVisible(false, owner: owner)
        #expect(store.lastFetchReport == full)
    }

    /// Every launch with live featured games starts a poll while the full refresh is in flight; both must be recorded.
    @Test func aPollStartedDuringAFullRefreshKeepsTheFullReportAndLog() async throws {
        let loader = ModeLoader(.payload(payload))
        let store = store(loader)
        await loader.hold()
        let refresh = Task { await store.refresh() }
        await settle(400)
        let enteredByRefresh = await loader.entered
        #expect(enteredByRefresh > 0)
        let poll = Task { await store.refreshLive() }
        await settle(400)
        #expect(await loader.entered > enteredByRefresh)  // both are in flight

        await loader.stopHolding()
        await loader.releaseHeld()
        await refresh.value
        await poll.value
        #expect(store.lastFullReport?.queries.count == LeagueCatalog.defaultQueries.count)
        #expect(store.lastPollReport != nil)
        let logged = store.diagnosticLogEntries.compactMap { entry -> LeagueQuery? in
            if case .queryFinished(let diagnostic) = entry.event { diagnostic.query } else { nil }
        }
        #expect(Set(logged).isSuperset(of: LeagueCatalog.defaultQueries))
        #expect(logged.count > LeagueCatalog.defaultQueries.count)
    }

    /// T1/T4: a poll discarded by last-owner cancellation is distinguishable from a superseded one, and its
    /// late completion neither publishes games nor a report.
    @Test func cancelledPollRecordsCancelledDiscard() async throws {
        let loader = ModeLoader(.payload(payload))
        let clock = ManualPlaybackClock()
        let store = store(loader, clock: clock)
        let games = store.games
        await loader.hold()
        store.setLiveContentVisible(true, owner: owner)
        await settle(400)
        #expect(await loader.entered > 0)
        store.setLiveContentVisible(false, owner: owner)
        await settle(400)
        await loader.stopHolding()
        await loader.releaseHeld()
        await settle(400)
        #expect(store.lastDiscardedPollReason == .cancelled)
        #expect(store.games == games)
        #expect(store.lastFetchReport == nil)
    }

    /// T1: full and poll reports are distinguishable, with trigger/completion/publication times present.
    @Test func pollReportIsDistinguishableFromFullReport() async throws {
        let loader = ModeLoader(.payload(payload))
        let fullStore = store(loader)
        await fullStore.refresh()
        let full = try #require(fullStore.lastFetchReport)
        #expect(full.kind == .full)
        #expect(full.startedAt != nil)
        #expect(full.publishedAt != nil)

        let clock = ManualPlaybackClock()
        let pollStore = store(loader, clock: clock)
        pollStore.setLiveContentVisible(true, owner: owner)
        await settle(600)
        pollStore.setLiveContentVisible(false, owner: owner)
        let poll = try #require(pollStore.lastFetchReport)
        #expect(poll.kind == .poll)
        #expect(poll.startedAt != nil && poll.publishedAt != nil)
        #expect(!poll.queries.isEmpty)
    }

    @Test func cancelledFetchKeepsPreviousReportAndGames() async throws {
        let loader = ModeLoader(.status(404))
        let store = store(loader)
        await store.refresh()
        let previous = try #require(store.lastFetchReport)
        let games = store.games

        await loader.hold()
        let entered = await loader.entered
        let task = Task { await store.refresh() }
        while await loader.entered == entered { await Task.yield() }
        task.cancel()
        await loader.stopHolding()
        await loader.releaseHeld()
        await task.value
        #expect(store.lastFetchReport == previous)
        #expect(store.games == games)
        #expect(store.isRefreshing == false)
    }

    @Test func lastLeaseCancellationDuringRetryDropsLateDiagnostics() async throws {
        let loader = ModeLoader(.status(502))
        let clock = ManualPlaybackClock()
        let retryGate = SearchTestGate()
        let store = store(loader, clock: clock, retrySleep: { _ in try await retryGate.wait() })
        store.setLiveContentVisible(true, owner: owner)
        await clock.advance(by: 30)
        await retryGate.untilEntered(1)
        await settle(200)
        let attemptsBefore = await loader.entered
        let waiting = await retryGate.entered
        #expect(attemptsBefore == waiting)  // each first attempt is waiting on its one retry

        store.setLiveContentVisible(false, owner: owner)  // last owner leaves (background screen)
        await settle(400)
        #expect(await retryGate.cancelled == waiting)
        #expect(await loader.entered == attemptsBefore)  // no second HTTP attempt
        #expect(store.lastFetchReport == nil)
        #expect(store.refreshProblem == nil)
    }

    // MARK: Task 3 – live log and toggle

    private static let sentinels = ["SENTINEL_PW", "SENTINEL_TOKEN", "SENTINEL_DESC", "SENTINEL_USER", "SENTINEL_HOST"]

    private static func secretFailure(_ code: URLError.Code) -> URLError {
        let address = URL(
            string: "https://SENTINEL_USER:SENTINEL_PW@SENTINEL_HOST.example/live/SENTINEL_USER/SENTINEL_PW/1.ts?token=SENTINEL_TOKEN")!
        return URLError(
            code, userInfo: [NSURLErrorFailingURLErrorKey: address, NSLocalizedDescriptionKey: "SENTINEL_DESC \(address.absoluteString)"])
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

    private func expectNoSentinels(_ store: ScheduleStore) {
        for text in visibleStrings(store) {
            for sentinel in Self.sentinels { #expect(!text.contains(sentinel)) }
        }
    }

    private func isSummary(_ entry: ScheduleDiagnosticLogEntry) -> Bool { !entry.isRequestDetail }

    @Test func toggleIsMemoryOnlyAndDefaultsOff() {
        let store = ScheduleStore(previewGames: PreviewData.games)
        #expect(store.verboseRequestLogging == false)
        #expect(store.diagnosticLogEntries.isEmpty)
        store.setVerboseRequestLogging(true)
        #expect(store.verboseRequestLogging)
        store.setVerboseRequestLogging(true)  // no-op
        #expect(store.diagnosticLogEntries.isEmpty)
        let next = ScheduleStore(previewGames: PreviewData.games)  // a new launch
        #expect(next.verboseRequestLogging == false)
        #expect(next.diagnosticLogEntries.isEmpty)
        #expect(next.lastFetchReport == nil)
    }

    @Test func summaryModeLogsOnlyQuerySummaries() async throws {
        let loader = ModeLoader(.status(502))
        let store = store(loader)
        await store.refresh()
        let entries = store.diagnosticLogEntries
        #expect(entries.count == LeagueCatalog.defaultQueries.count + Self.fallbackRows)
        #expect(entries.allSatisfy(isSummary))
    }

    @Test func verboseOffKeepsSummariesAndDropsDetails() async throws {
        let loader = ModeLoader(.status(502))
        let store = store(loader)
        store.setVerboseRequestLogging(true)
        await store.refresh()
        let all = store.diagnosticLogEntries
        let queries = LeagueCatalog.defaultQueries.count + Self.fallbackRows
        #expect(all.count > queries)
        #expect(all.filter(\.isRequestDetail).contains { if case .retryScheduled = $0.event { true } else { false } })
        #expect(all.filter(\.isRequestDetail).contains { if case .attemptFinished = $0.event { true } else { false } })
        let report = try #require(store.lastFetchReport)
        let summaryIDs = all.filter(isSummary).map(\.id)

        store.setVerboseRequestLogging(false)
        #expect(store.diagnosticLogEntries.map(\.id) == summaryIDs)
        #expect(store.diagnosticLogEntries.count == queries)
        #expect(store.lastFetchReport == report)
    }

    @Test func enablingDoesNotBackfillOrFetch() async throws {
        let loader = ModeLoader(.status(502))
        let store = store(loader)
        await store.refresh()
        let before = store.diagnosticLogEntries
        let report = store.lastFetchReport
        let requests = await loader.entered
        store.setVerboseRequestLogging(true)
        await settle(100)
        #expect(store.diagnosticLogEntries == before)
        #expect(store.lastFetchReport == report)
        #expect(await loader.entered == requests)
        await store.refresh()  // only future events carry details
        #expect(store.diagnosticLogEntries.contains { $0.isRequestDetail })
    }

    @Test func liveSinkUpdatesBeforeReportCompletes() async throws {
        let loader = ModeLoader(.status(404))
        let store = store(loader)
        await loader.hold(matching: "sport=mma")
        let task = Task { await store.refresh() }
        var spins = 0
        while store.diagnosticLogEntries.count < LeagueCatalog.defaultQueries.count - 1, spins < 20_000 {
            await Task.yield()
            spins += 1
        }
        #expect(store.diagnosticLogEntries.count == LeagueCatalog.defaultQueries.count - 1)
        #expect(store.lastFetchReport == nil)  // the fetch is still waiting on the held URL
        #expect(store.isRefreshing)
        await loader.stopHolding()
        await loader.releaseHeld()
        await task.value
        #expect(store.diagnosticLogEntries.count == LeagueCatalog.defaultQueries.count + Self.fallbackRows)
        #expect(store.lastFetchReport != nil)
    }

    @Test func staleFetchEventsAreDropped() async throws {
        let loader = ModeLoader(.error(Self.secretFailure(.notConnectedToInternet)))
        let clock = ManualPlaybackClock()
        let store = store(loader, clock: clock)
        store.setVerboseRequestLogging(true)
        await loader.hold()
        store.setLiveContentVisible(true, owner: owner)
        await settle(400)
        #expect(await loader.entered > 0)

        await loader.setMode(.error(Self.secretFailure(.cannotFindHost)))
        await loader.stopHolding()
        await store.refresh()
        let after = store.diagnosticLogEntries
        #expect(after.count > 0)
        for entry in after {
            if case .queryFinished(let row) = entry.event {
                #expect(row.matchedTargetCount + row.missingTargetCount + row.failedTargetCount == 0)
            }
        }

        await loader.releaseHeld()  // the older poll finishes late
        await settle(400)
        store.setLiveContentVisible(false, owner: owner)
        #expect(store.diagnosticLogEntries == after)
        expectNoSentinels(store)
    }

    @Test func cancelledFetchAddsNoLogEntries() async throws {
        let loader = ModeLoader(.error(Self.secretFailure(.notConnectedToInternet)))
        let store = store(loader)
        store.setVerboseRequestLogging(true)
        await store.refresh()
        let before = store.diagnosticLogEntries

        await loader.hold()
        let entered = await loader.entered
        let task = Task { await store.refresh() }
        while await loader.entered == entered { await Task.yield() }
        task.cancel()
        await loader.stopHolding()
        await loader.releaseHeld()
        await task.value
        #expect(store.diagnosticLogEntries == before)
        #expect(!before.isEmpty)
        expectNoSentinels(store)
    }

    @Test func lastLeaseCancellationWithVerboseOnKeepsOnlyArrivedSafeDetails() async throws {
        let loader = ModeLoader(.error(Self.secretFailure(.timedOut)))
        let clock = ManualPlaybackClock()
        let retryGate = SearchTestGate()
        let store = store(loader, clock: clock, retrySleep: { _ in try await retryGate.wait() })
        store.setVerboseRequestLogging(true)
        store.setLiveContentVisible(true, owner: owner)
        await clock.advance(by: 30)
        await retryGate.untilEntered(1)
        await settle(200)
        let waiting = await retryGate.entered

        store.setLiveContentVisible(false, owner: owner)
        await settle(400)
        let kept = store.diagnosticLogEntries
        #expect(await retryGate.cancelled == waiting)
        #expect(kept.count == waiting * 2)  // one attempt + one retry notice per waiting URL, nothing later
        #expect(kept.allSatisfy { $0.isRequestDetail })
        #expect(store.lastFetchReport == nil)
        await settle(200)
        #expect(store.diagnosticLogEntries == kept)
        expectNoSentinels(store)
    }

    @Test func diagnosticsNeverDisplayPlantedSecrets() async throws {
        let secretAddress = URL(
            string: "https://SENTINEL_USER:SENTINEL_PW@SENTINEL_HOST.example/live/SENTINEL_USER/SENTINEL_PW/1.ts?token=SENTINEL_TOKEN")!
        let failure = URLError(
            .notConnectedToInternet,
            userInfo: [
                NSURLErrorFailingURLErrorKey: secretAddress,
                NSLocalizedDescriptionKey: "SENTINEL_DESC \(secretAddress.absoluteString)",
            ])
        let loader = ModeLoader(.error(failure))
        let store = store(loader)
        store.setVerboseRequestLogging(true)
        await store.refresh()
        let report = try #require(store.lastFetchReport)
        #expect(report.queries.allSatisfy { $0.outcome == .network })
        #expect(store.diagnosticLogEntries.contains { $0.isRequestDetail })
        expectNoSentinels(store)

        // Hostile addresses are refused by the label boundary, which then shows fixed text.
        let query = LeagueQuery(sport: .soccer, leagueSlug: nil)
        #expect(ScheduleRequestLabel(url: secretAddress, query: query) == nil)
        let hostile = ScheduleAttemptDiagnostic(
            query: query, urlIndex: 0, attempt: 1, request: ScheduleRequestLabel(url: secretAddress, query: query),
            outcome: .network, duration: .seconds(1), gameCount: 0, timestamp: .now)
        let line = ScheduleDiagnosticsPresentation.logLine(
            for: ScheduleDiagnosticLogEntry(event: .attemptFinished(hostile)), locale: Locale(identifier: "en_US"),
            timeZone: .gmt)
        #expect(line.hasSuffix("Request details unavailable."))
        for sentinel in Self.sentinels { #expect(!line.contains(sentinel)) }
    }
}
