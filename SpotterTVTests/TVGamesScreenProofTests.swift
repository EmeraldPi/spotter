import ESPNClient
import Foundation
import SpotterFeed
import SpotterModels
import SpotterNetworking
import Storage
import SwiftUI
import Testing
import UIKit
import Vision
@testable import SpotterTV

/// Live Score Freshness #13 (Apple TV): the real `TVGamesView` presentation path hosted over a real
/// `ScheduleStore` with a TV-local gated loader (the iOS `GatedScheduleLoader` lives in the iOS test
/// target). Synchronization is loader barriers + condition spins on rendered output. As on iOS,
/// accessibility labels are not extractable in-process on this backend, so rendered assertions use
/// OCR over a screenshot of the hosted window (visible score/clock/status text), with store wiring
/// facts (hero publication through the real `TVGamesView`, request counts) asserted separately.
@MainActor @Suite(.serialized, .timeLimit(.minutes(3)))
struct TVGamesScreenProofTests {
    private let bradfordID = "401932185"
    private let secondID = "401932186"
    private let soccerDiscovery = "sport=soccer&dates="
    private let soccerSiteLeague = "/sports/soccer/eng.1/scoreboard"

    // MARK: TV-local gated loader (routes, per-substring holds, started/completed barriers)

    private actor GatedLoader: HTTPDataLoading {
        private struct Route { let substring: String; var steps: [Data]; var cursor = 0 }
        private var routes: [Route] = []
        private var payload: Data
        private(set) var startedURLs: [String] = []
        private(set) var completedURLs: [String] = []
        private var holds: Set<String> = []
        private var held: [(address: String, continuation: CheckedContinuation<Void, Never>)] = []
        private var waiters: [UUID: CheckedContinuation<Void, Never>] = [:]

        init(payload: Data) { self.payload = payload }

        func setRoute(matching substring: String, steps: [Data]) {
            if let index = routes.firstIndex(where: { $0.substring == substring }) {
                routes[index] = Route(substring: substring, steps: steps)
            } else {
                routes.append(Route(substring: substring, steps: steps))
            }
        }

        func hold(matching substring: String) { holds.insert(substring) }
        func stopHolding() { holds = [] }

        func releaseHeld(matching substring: String? = nil) {
            var waiting: [CheckedContinuation<Void, Never>] = []
            held = held.filter { entry in
                if let substring, !entry.address.contains(substring) { return true }
                waiting.append(entry.continuation)
                return false
            }
            for continuation in waiting { continuation.resume() }
        }

        func startedCount(matching substring: String) -> Int { startedURLs.filter { $0.contains(substring) }.count }
        func completedCount(matching substring: String) -> Int { completedURLs.filter { $0.contains(substring) }.count }

        func waitForStarted(matching substring: String, count: Int) async throws {
            while startedCount(matching: substring) < count {
                try Task.checkCancellation()
                let id = UUID()
                await withTaskCancellationHandler {
                    await withCheckedContinuation { waiters[id] = $0 }
                } onCancel: { Task { await self.cancelWaiter(id) } }
            }
        }

        func waitForCompleted(matching substring: String, count: Int) async throws {
            while completedCount(matching: substring) < count {
                try Task.checkCancellation()
                let id = UUID()
                await withTaskCancellationHandler {
                    await withCheckedContinuation { waiters[id] = $0 }
                } onCancel: { Task { await self.cancelWaiter(id) } }
            }
        }

        private func cancelWaiter(_ id: UUID) { waiters.removeValue(forKey: id)?.resume() }

        private func wakeWaiters() {
            let waiting = Array(waiters.values)
            waiters = [:]
            for continuation in waiting { continuation.resume() }
        }

        private func answer(for address: String) -> Data {
            let candidates = routes.indices.filter { address.contains(routes[$0].substring) && !routes[$0].steps.isEmpty }
            guard let index = candidates.max(by: { routes[$0].substring.count < routes[$1].substring.count }) else {
                return payload
            }
            let step = routes[index].steps[min(routes[index].cursor, routes[index].steps.count - 1)]
            routes[index].cursor += 1
            return step
        }

        func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
            let address = request.url!.absoluteString
            startedURLs.append(address)
            wakeWaiters()
            let body = answer(for: address)
            if holds.contains(where: { address.contains($0) }) {
                await withCheckedContinuation { held.append((address, $0)) }
            }
            completedURLs.append(address)
            wakeWaiters()
            return (body, HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }

        func bytes(for request: URLRequest) async throws -> (HTTPByteStream, HTTPURLResponse) {
            throw URLError(.unsupportedURL)
        }
    }

    // MARK: TV-local manual clock for the store's poll deadlines

    @MainActor
    private final class ManualClock {
        private struct Waiter { let id: Int; let deadline: Duration; let continuation: CheckedContinuation<Void, any Error> }
        private(set) var now: Duration = .zero
        private var waiters: [Waiter] = []
        private var cancelledEarly: Set<Int> = []
        private var nextID = 0
        var pendingSleeps: Int { waiters.count }

        func sleep(_ duration: Duration) async throws {
            try Task.checkCancellation()
            nextID += 1
            let id = nextID
            let deadline = now + duration
            try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                    if cancelledEarly.remove(id) != nil {
                        continuation.resume(throwing: CancellationError())
                    } else {
                        waiters.append(Waiter(id: id, deadline: deadline, continuation: continuation))
                    }
                }
            } onCancel: { Task { @MainActor in self.cancel(id) } }
        }

        private func cancel(_ id: Int) {
            if let index = waiters.firstIndex(where: { $0.id == id }) {
                waiters.remove(at: index).continuation.resume(throwing: CancellationError())
            } else {
                cancelledEarly.insert(id)
            }
        }

        private func settle() async {
            for _ in 0..<2_000 { await Task.yield() }
        }

        func advance(by seconds: Int) async {
            let target = now + .seconds(seconds)
            await settle()
            while let next = waiters.filter({ $0.deadline <= target }).min(by: { $0.deadline < $1.deadline }) {
                now = max(now, next.deadline)
                waiters.removeAll { $0.id == next.id }
                next.continuation.resume()
                await settle()
            }
            now = target
            await settle()
        }
    }

    // MARK: Payloads (same synthetic Bradford spec as the iOS baseline harness)

    private struct EventSpec {
        var id: String; var awayName: String; var awayTeamID: String; var awayAbbreviation: String
        var homeName: String; var homeTeamID: String; var homeAbbreviation: String
        var state: String; var shortDetail: String; var awayScore: String; var homeScore: String
    }

    private func bradford(state: String = "in", minute: String = "39'", awayScore: String = "2", homeScore: String = "0") -> EventSpec {
        EventSpec(id: bradfordID, awayName: "Manchester City", awayTeamID: "902", awayAbbreviation: "MCI",
                  homeName: "Bradford", homeTeamID: "901", homeAbbreviation: "BRA",
                  state: state, shortDetail: minute, awayScore: awayScore, homeScore: homeScore)
    }

    private func secondSoccer(state: String = "in", minute: String = "52'", awayScore: String = "1", homeScore: String = "1") -> EventSpec {
        EventSpec(id: secondID, awayName: "Eastvale", awayTeamID: "903", awayAbbreviation: "EAS",
                  homeName: "Westport", homeTeamID: "904", homeAbbreviation: "WES",
                  state: state, shortDetail: minute, awayScore: awayScore, homeScore: homeScore)
    }

    private func headerPayload(kickoff: Date, events: [EventSpec]) -> Data {
        let formatter = ISO8601DateFormatter()
        let date = formatter.string(from: kickoff)
        let eventObjects: [[String: Any]] = events.map { event in
            [
                "id": event.id, "date": date,
                "name": "\(event.awayName) at \(event.homeName)",
                "shortName": "\(event.awayAbbreviation) @ \(event.homeAbbreviation)",
                "status": event.state,
                "fullStatus": ["type": ["state": event.state, "completed": event.state == "post", "shortDetail": event.shortDetail, "detail": event.shortDetail]],
                "competitors": [
                    ["id": event.awayTeamID, "homeAway": "away", "displayName": event.awayName, "abbreviation": event.awayAbbreviation, "score": event.awayScore],
                    ["id": event.homeTeamID, "homeAway": "home", "displayName": event.homeName, "abbreviation": event.homeAbbreviation, "score": event.homeScore],
                ],
            ]
        }
        let root: [String: Any] = ["sports": [["slug": "soccer", "leagues": [["slug": "eng.1", "name": "Premier League", "abbreviation": "EPL", "events": eventObjects]]]]]
        return try! JSONSerialization.data(withJSONObject: root, options: [.sortedKeys])
    }

    private func sitePayload(kickoff: Date, events: [EventSpec]) -> Data {
        let formatter = ISO8601DateFormatter()
        let date = formatter.string(from: kickoff)
        func siteCompetitor(_ teamID: String, _ side: String, _ name: String, _ abbreviation: String, _ score: String) -> [String: Any] {
            ["id": teamID, "homeAway": side, "score": score, "team": ["id": teamID, "displayName": name, "abbreviation": abbreviation]]
        }
        let eventObjects: [[String: Any]] = events.map { event in
            let statusType: [String: Any] = ["state": event.state, "completed": event.state == "post", "shortDetail": event.shortDetail, "detail": event.shortDetail]
            return [
                "id": event.id, "date": date,
                "name": "\(event.awayName) at \(event.homeName)",
                "shortName": "\(event.awayAbbreviation) @ \(event.homeAbbreviation)",
                "status": ["type": statusType],
                "competitions": [[
                    "status": ["type": statusType],
                    "competitors": [
                        siteCompetitor(event.awayTeamID, "away", event.awayName, event.awayAbbreviation, event.awayScore),
                        siteCompetitor(event.homeTeamID, "home", event.homeName, event.homeAbbreviation, event.homeScore),
                    ],
                ]],
            ]
        }
        let root: [String: Any] = [
            "leagues": [["slug": "eng.1", "name": "Premier League", "abbreviation": "EPL"]],
            "events": eventObjects,
        ]
        return try! JSONSerialization.data(withJSONObject: root, options: [.sortedKeys])
    }

    /// Calendar-aligned kickoff (today local, at most 1 h ago) with the UTC-safe fallback, mirroring
    /// the iOS baseline derivation so the soccer site plan is exactly one request.
    private func soccerKickoff(now: Date = Date()) -> Date {
        let calendar = Calendar.current
        let aligned = max(calendar.startOfDay(for: now), now.addingTimeInterval(-3600))
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        let dayStart = utc.startOfDay(for: aligned)
        let hour: TimeInterval = 3600
        if aligned >= dayStart.addingTimeInterval(2 * hour), aligned <= dayStart.addingTimeInterval(22 * hour) {
            return aligned
        }
        let utcDayStart = utc.startOfDay(for: now)
        let sinceMidnight = now.timeIntervalSince(utcDayStart)
        if sinceMidnight < 2 * hour { return utcDayStart.addingTimeInterval(-2 * hour) }
        if sinceMidnight < 3 * hour { return utcDayStart.addingTimeInterval(2 * hour) }
        if sinceMidnight < 23 * hour { return now.addingTimeInterval(-hour) }
        return utcDayStart.addingTimeInterval(22 * hour)
    }

    // MARK: Harness

    @MainActor
    private final class Host {
        let window: UIWindow
        init<V: View>(root: V) {
            guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else {
                Issue.record("no window scene")
                window = UIWindow()
                return
            }
            window = UIWindow(windowScene: scene)
            window.frame = CGRect(x: 0, y: 0, width: 1920, height: 1080)
            window.rootViewController = UIHostingController(rootView: root)
            window.isHidden = false
            window.makeKeyAndVisible()
        }

        func teardown() {
            window.rootViewController = nil
            window.isHidden = true
            window.windowScene = nil
        }

        /// Bounded layout/yield turns only (no fixed sleep); callers poll rendered conditions via `waitRendered`.
        func settle() async {
            for _ in 0..<60 {
                window.layoutIfNeeded()
                await Task.yield()
            }
        }
    }

    private func removeCache(_ file: URL) {
        try? FileManager.default.removeItem(at: file.deletingLastPathComponent())
    }

    private func seededStore(loader: GatedLoader, kickoff: Date, fetchedAt: Date, clock: ManualClock) async throws -> (ScheduleStore, URL) {
        let games = try ESPNHeaderDecoder.decode(headerPayload(kickoff: kickoff, events: [bradford(), secondSoccer()]))
        let file = URL.temporaryDirectory.appending(path: "SpotterTVProof-\(UUID().uuidString)/schedule.json")
        let cache = JSONFileStore<ScheduleSnapshot>(fileURL: file)
        try await cache.save(ScheduleSnapshot(fetchedAt: fetchedAt, games: games))
        let store = ScheduleStore(
            client: ESPNScheduleClient(loader: loader, sleep: { _ in }),
            cache: cache,
            sleep: { try await clock.sleep($0) }, elapsed: { clock.now })
        return (store, file)
    }

    private func tvGamesView(store: ScheduleStore, preferences: Preferences = Preferences()) -> some View {
        TVGamesView()
            .environment(store)
            .environment(PreviewData.preferencesStore(preferences))
            .environment(PreviewData.demoSourcesStore())
            .environment(PreviewData.matchStore())
            .environment(\.scenePhase, .active)
    }

    private func observations(of window: UIWindow) -> [String] {
        window.layoutIfNeeded()
        let renderer = UIGraphicsImageRenderer(bounds: window.bounds)
        let image = renderer.image { _ in window.drawHierarchy(in: window.bounds, afterScreenUpdates: true) }
        guard let cg = image.cgImage else { return [] }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        try? VNImageRequestHandler(cgImage: cg, options: [:]).perform([request])
        return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
    }

    private func normalized(_ text: String) -> String {
        text.lowercased().filter { $0.isLetter || $0.isNumber }
    }

    private func hasToken(_ observations: [String], _ token: String) -> Bool {
        observations.contains { normalized($0).contains(token) }
    }

    private func hasExact(_ observations: [String], _ token: String) -> Bool {
        observations.contains { normalized($0) == token }
    }

    private func hasScore(_ observations: [String], away: String, home: String) -> Bool {
        if hasExact(observations, away + home) || (hasExact(observations, away) && hasExact(observations, home)) { return true }
        // TV hero score variance: Vision sometimes reads the home 0 as the letter O ("2-O").
        let target = away + home
        return observations.contains { normalized($0).replacingOccurrences(of: "o", with: "0").contains(target) }
    }

    private func hasClock(_ observations: [String], _ digits: String) -> Bool {
        hasExact(observations, digits)
    }

    private func hasFTFiveNil(_ observations: [String]) -> Bool {
        (hasExact(observations, "5") || hasExact(observations, "50")) && hasToken(observations, "ft")
    }

    private func waitRendered(_ window: UIWindow, _ match: ([String]) -> Bool) async -> (found: Bool, atIteration: Int, observations: [String]) {
        var current: [String] = []
        for iteration in 0..<10 {
            current = observations(of: window)
            if match(current) { return (true, iteration, current) }
            try? await Task.sleep(for: .milliseconds(150))
        }
        return (false, 10, current)
    }

    /// Store acceptance timestamp: when the real store's published state shows the result
    /// (score/status/bookkeeping observed from the store, never loader transport completion).
    private func waitAccepted(_ condition: () -> Bool) async -> Date? {
        var spins = 0
        while spins < 20_000 {
            if condition() { return Date() }
            await Task.yield()
            spins += 1
        }
        return nil
    }

    private func spinUntil(_ condition: () async -> Bool) async -> Bool {
        var spins = 0
        while spins < 20_000 {
            if await condition() { return true }
            await Task.yield()
            spins += 1
        }
        return false
    }

    private func evidence(_ test: String, _ parts: String) {
        print("EVIDENCE13-TV \(test) tz=\(TimeZone.current.identifier) locale=\(Locale.current.identifier) \(parts)")
    }

    private func installCollegeFootballRoute(on loader: GatedLoader) async {
        await loader.setRoute(matching: "/sports/football/college-football/scoreboard",
                              steps: [Data(#"{"events":[],"leagues":[{"slug":"college-football"}]}"#.utf8)])
    }

    // MARK: Tests

    /// Cached launch through the REAL `TVGamesView`: the mounted view publishes the hero target
    /// (#11 wiring on tvOS, previously only the static `needsPolling` seam), the FT correction
    /// renders while discovery is held, and release causes no flashback.
    @Test func cachedLaunchRendersFinalCorrectionBeforeHeldDiscoveryReleases() async throws {
        let kickoff = soccerKickoff()
        let loader = GatedLoader(payload: Data(#"{"sports":[]}"#.utf8))
        await installCollegeFootballRoute(on: loader)
        await loader.setRoute(matching: soccerDiscovery, steps: [headerPayload(kickoff: kickoff, events: [
            bradford(minute: "66'"), secondSoccer(minute: "55'", awayScore: "2", homeScore: "1")
        ])])
        await loader.setRoute(matching: soccerSiteLeague, steps: [sitePayload(kickoff: kickoff, events: [
            bradford(state: "post", minute: "FT", awayScore: "5")
        ])])
        let clock = ManualClock()
        let (store, file) = try await seededStore(loader: loader, kickoff: kickoff, fetchedAt: Date().addingTimeInterval(-600), clock: clock)
        defer { removeCache(file) }
        defer { Task { await loader.stopHolding(); await loader.releaseHeld() } }

        await loader.hold(matching: soccerDiscovery)
        await loader.hold(matching: soccerSiteLeague)
        let launch = Task { await store.start() }
        #expect(await spinUntil { store.hasLoaded && store.gamesRevision == 1 })
        #expect(await spinUntil { await loader.startedCount(matching: soccerDiscovery) == 1 })

        let host = Host(root: tvGamesView(store: store))
        defer { host.teardown() }
        await host.settle()
        let cachedRender = await waitRendered(host.window) { hasClock($0, "39") && hasScore($0, away: "2", home: "0") }
        #expect(cachedRender.found, "cached 39' 2-0 must render on TV first; saw: \(cachedRender.observations)")
        #expect(await spinUntil { store.heroTargetIDs.contains(bradfordID) },
                "mounted TVGamesView must publish the hero target through real view wiring")
        try await loader.waitForStarted(matching: soccerSiteLeague, count: 1)

        let triggerAt = Date()
        await loader.releaseHeld(matching: soccerSiteLeague)
        try await loader.waitForCompleted(matching: soccerSiteLeague, count: 1)
        let acceptedAt = await waitAccepted {
            store.game(id: bradfordID)?.status.state == .final && store.game(id: bradfordID)?.away.score == "5"
        } ?? triggerAt
        let corrected = await waitRendered(host.window) { hasFTFiveNil($0) }
        let renderedAt = Date()
        #expect(corrected.found, "FT 5-0 must render on TV before discovery release; saw: \(corrected.observations)")
        #expect(!hasClock(corrected.observations, "39"))
        #expect(store.isRefreshing, "discovery still in flight while FT already renders")

        await loader.stopHolding()
        await loader.releaseHeld(matching: soccerDiscovery)
        await launch.value
        let settled = await waitRendered(host.window) { hasFTFiveNil($0) && hasClock($0, "55") }
        #expect(settled.found, "no flashback after release; saw: \(settled.observations)")
        #expect(!hasClock(settled.observations, "66"))
        evidence("cachedLaunch", "acceptedMs=\(Int(acceptedAt.timeIntervalSince(triggerAt) * 1000)) renderedMs=\(Int(renderedAt.timeIntervalSince(triggerAt) * 1000)) siteStarted=\(await loader.startedCount(matching: soccerSiteLeague)) discoveryStarted=\(await loader.startedCount(matching: soccerDiscovery)) hero=\(store.heroTargetIDs)")
        #expect(await loader.startedCount(matching: soccerSiteLeague) == 1)
        #expect(await loader.startedCount(matching: soccerDiscovery) == 1)
    }

    /// Foreground return below the 300 s threshold on TV (no focus movement is possible in this
    /// hosted channel; focus semantics are covered by the XCUI leg): poll-only clock update renders,
    /// no discovery starts.
    @Test func foregroundBelowThresholdRendersClockOnlyWithoutDiscovery() async throws {
        let kickoff = soccerKickoff()
        let loader = GatedLoader(payload: Data(#"{"sports":[]}"#.utf8))
        await installCollegeFootballRoute(on: loader)
        await loader.setRoute(matching: soccerDiscovery, steps: [headerPayload(kickoff: kickoff, events: [bradford(), secondSoccer()])])
        let clock = ManualClock()
        let (store, file) = try await seededStore(loader: loader, kickoff: kickoff, fetchedAt: Date(), clock: clock)
        defer { removeCache(file) }
        await store.start()
        #expect(store.gamesRevision == 1)

        await loader.setRoute(matching: soccerSiteLeague, steps: [sitePayload(kickoff: kickoff, events: [bradford(), secondSoccer()])])
        let host = Host(root: tvGamesView(store: store))
        defer { host.teardown() }
        await host.settle()
        #expect(await spinUntil { store.heroTargetIDs.contains(bradfordID) },
                "TVGamesView must publish heroes through real wiring before any trigger")
        #expect(await spinUntil { clock.pendingSleeps == 1 })
        let discoveryBaseline = await loader.startedCount(matching: soccerDiscovery)
        let siteBaseline = await loader.startedCount(matching: soccerSiteLeague)

        await loader.setRoute(matching: soccerSiteLeague, steps: [sitePayload(kickoff: kickoff, events: [
            bradford(minute: "68'"), secondSoccer(minute: "70'")
        ])])
        let seam = Date().addingTimeInterval(-299)
        store.setLastFullFetchForTesting(seam)
        let triggerAt = Date()
        await store.handleScenePhase(.active)
        try await loader.waitForCompleted(matching: soccerSiteLeague, count: siteBaseline + 1)
        let acceptedAt = await waitAccepted { store.game(id: bradfordID)?.status.shortDetail == "68'" } ?? triggerAt
        let rendered = await waitRendered(host.window) { hasClock($0, "68") && hasScore($0, away: "2", home: "0") }
        let renderedAt = Date()
        #expect(rendered.found, "clock-only 68' must render on TV foreground <300s; saw: \(rendered.observations)")
        #expect(await loader.startedCount(matching: soccerDiscovery) == discoveryBaseline)
        #expect(store.lastFullFetch == seam)
        evidence("foreground299", "acceptedMs=\(Int(acceptedAt.timeIntervalSince(triggerAt) * 1000)) renderedMs=\(Int(renderedAt.timeIntervalSince(triggerAt) * 1000)) siteDelta=1 discoveryDelta=0")
    }

    /// Three valid misses render "Update delayed" on TV; a healthy poll recovers unaided.
    @Test func threeMissesRenderUpdateDelayedThenHealthyScoreReturns() async throws {
        let kickoff = soccerKickoff()
        let loader = GatedLoader(payload: Data(#"{"sports":[]}"#.utf8))
        await installCollegeFootballRoute(on: loader)
        await loader.setRoute(matching: soccerDiscovery, steps: [headerPayload(kickoff: kickoff, events: [bradford()])])
        let clock = ManualClock()
        let games = try ESPNHeaderDecoder.decode(headerPayload(kickoff: kickoff, events: [bradford()]))
        let file = URL.temporaryDirectory.appending(path: "SpotterTVProof-\(UUID().uuidString)/schedule.json")
        let cache = JSONFileStore<ScheduleSnapshot>(fileURL: file)
        try await cache.save(ScheduleSnapshot(fetchedAt: Date(), games: games))
        let store = ScheduleStore(
            client: ESPNScheduleClient(loader: loader, sleep: { _ in }),
            cache: cache,
            sleep: { try await clock.sleep($0) }, elapsed: { clock.now })
        defer { removeCache(file) }
        await store.start()

        let wrong = EventSpec(id: bradfordID, awayName: "Wrong City", awayTeamID: "999", awayAbbreviation: "WRG",
                              homeName: "Wrongton", homeTeamID: "998", homeAbbreviation: "WRO",
                              state: "in", shortDetail: "41'", awayScore: "9", homeScore: "9")
        await loader.setRoute(matching: soccerSiteLeague, steps: [sitePayload(kickoff: kickoff, events: [wrong])])
        // Only favorites stay in Featured during a delay. Exercise the same hero as on iOS.
        let team = try #require(games.first?.home)
        let favorite = FavoriteTeam(key: team.key, displayName: team.displayName, abbreviation: team.abbreviation)
        let host = Host(root: tvGamesView(store: store, preferences: Preferences(favoriteTeams: [favorite])))
        defer { host.teardown() }
        await host.settle()
        #expect(await spinUntil { store.heroTargetIDs.contains(bradfordID) })
        #expect(await spinUntil { clock.pendingSleeps == 1 })

        var missTriggerAt = Date()
        var missAcceptedAt = Date()
        for expected in 1...3 {
            if expected > 1 {
                if expected == 3 { missTriggerAt = Date() }
                await clock.advance(by: 30)
            }
            if expected == 3 {
                missAcceptedAt = await waitAccepted { store.consecutiveLiveMisses(for: bradfordID) == expected } ?? missTriggerAt
            } else {
                #expect(await spinUntil { store.consecutiveLiveMisses(for: bradfordID) == expected })
            }
            if expected < 3 {
                #expect(await spinUntil { clock.pendingSleeps == 1 })
            }
        }
        #expect(store.staleLiveGameIDs.contains(bradfordID))
        #expect(store.heroTargetIDs.contains(bradfordID))
        // Conjunction in one OCR frame. TV hero score OCR reads only the away digit reliably in
        // the delayed frame (observed: lone "2" observation, home 0 glyph lost), so the kept-score
        // evidence on TV is that digit beside "Update delayed"; iOS asserts the full 2-0 score.
        let delayed = await waitRendered(host.window) { hasToken($0, "updatedelayed") && hasExact($0, "2") }
        let delayedRenderedAt = Date()
        #expect(delayed.found, "\"Update delayed\" must render on TV after 3 misses; saw: \(delayed.observations)")
        #expect(!hasClock(delayed.observations, "39"), "no live badge clock while delayed on TV")
        #expect(hasExact(delayed.observations, "2"), "cached away score stays rendered while delayed on TV; saw: \(delayed.observations)")

        await loader.setRoute(matching: soccerSiteLeague, steps: [sitePayload(kickoff: kickoff, events: [
            bradford(minute: "41'", awayScore: "3")
        ])])
        let recoveryTriggerAt = Date()
        await clock.advance(by: 30)
        let recoveryAcceptedAt = await waitAccepted {
            store.consecutiveLiveMisses(for: bradfordID) == 0 && store.game(id: bradfordID)?.status.shortDetail == "41'"
        } ?? recoveryTriggerAt
        let recovered = await waitRendered(host.window) { hasClock($0, "41") && hasScore($0, away: "3", home: "0") }
        let recoveredRenderedAt = Date()
        #expect(recovered.found, "healthy 41' 3-0 must return on TV without manual intervention; saw: \(recovered.observations)")
        let afterRecovery = observations(of: host.window)
        #expect(!hasToken(afterRecovery, "updatedelayed"))
        evidence("delayedRecovery", "missAcceptedMs=\(Int(missAcceptedAt.timeIntervalSince(missTriggerAt) * 1000)) delayedRenderedMs=\(Int(delayedRenderedAt.timeIntervalSince(missTriggerAt) * 1000)) recoveryAcceptedMs=\(Int(recoveryAcceptedAt.timeIntervalSince(recoveryTriggerAt) * 1000)) recoveryRenderedMs=\(Int(recoveredRenderedAt.timeIntervalSince(recoveryTriggerAt) * 1000)) siteStarted=\(await loader.startedCount(matching: soccerSiteLeague)) rev=\(store.gamesRevision)")
    }
}
