import ESPNClient
import Foundation
import SpotterFeed
import SpotterModels
import SwiftUI
import Testing
import UIKit
import Vision
@testable import Spotter

/// Live Score Freshness #13 (iPhone): the REAL presentation path end-to-end — a hosted real
/// `GamesView` over a real `ScheduleStore`/`ESPNScheduleClient` with a `GatedScheduleLoader`.
/// Synchronization is loader barriers (`waitForStarted`/`waitForCompleted`) plus condition spins on
/// rendered output; there are no sleeps modelling time (the manual clock owns poll deadlines).
///
/// Rendered-output channel: on this backend (iOS 27 SwiftUI platform views) accessibility labels are
/// NOT extractable in-process (probed during #13: `accessibilityElements` is nil/empty and text is
/// vectorized into SDF layers), so these tests assert the rendered result by OCR over a screenshot of
/// the hosted window — the same visible score/clock/status text a user sees — plus element
/// presence/absence in that text. Store wiring facts (hero publication, lease polls, request counts)
/// are asserted separately from rendered text, never reconstructed from the builder in assertions.
@MainActor @Suite(.serialized, .timeLimit(.minutes(3)))
struct GamesScreenProofTests {
    private typealias Baseline = ScheduleBaseline

    // MARK: Hosted window

    @MainActor final class Host {
        let window: UIWindow
        init<V: View>(root: V, width: CGFloat = 430) {
            guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else {
                Issue.record("no window scene")
                window = UIWindow()
                return
            }
            window = UIWindow(windowScene: scene)
            window.frame = CGRect(x: 0, y: 0, width: width, height: 1100)
            window.rootViewController = UIHostingController(rootView: root)
            window.isHidden = false
            window.makeKeyAndVisible()
        }

        func teardown() {
            window.rootViewController = nil
            window.isHidden = true
            window.windowScene = nil
        }

        /// Bounded layout/yield turns only (no fixed sleep): onAppear wiring and the first render
        /// are driven by layout passes; callers needing a rendered condition poll via `waitRendered`.
        func settle() async {
            for _ in 0..<60 {
                window.layoutIfNeeded()
                await Task.yield()
            }
        }
    }

    private func gamesView(store: ScheduleStore, preferences: Preferences = Preferences(), filter: FeedFilter = FeedFilter(), day: ScheduleDay = .today) -> some View {
        GamesView(initialDay: day, initialFilter: filter)
            .environment(store)
            .environment(PreviewData.preferencesStore(preferences))
            .environment(PreviewData.demoSourcesStore())
            .environment(PreviewData.matchStore())
            .environment(PlaybackCoordinator.preview())
            .environment(\.scenePhase, .active)
    }

    // MARK: OCR rendered text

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

    /// True when any single OCR observation contains `token` after normalization (digits/letters
    /// only). Observation-scoped on purpose: joining all observations first creates false hits
    /// across boundaries (e.g. "ft" inside unrelated words). Multi-word lines ("Update delayed")
    /// arrive as single observations at these font sizes.
    private func hasToken(_ observations: [String], _ token: String) -> Bool {
        observations.contains { normalized($0).contains(token) }
    }

    /// True when some observation's normalized form is exactly `token` (score/clock glyphs Vision
    /// sometimes splits into separate observations, e.g. "5" and "0" for "5-0").
    private func hasExact(_ observations: [String], _ token: String) -> Bool {
        observations.contains { normalized($0) == token }
    }

    /// A rendered score (away–home) under OCR's segmentation variance: one "50" observation, or
    /// the two digit observations the big hero score sometimes splits into.
    private func hasScore(_ observations: [String], away: String, home: String) -> Bool {
        hasExact(observations, away + home) || (hasExact(observations, away) && hasExact(observations, home))
    }

    /// A rendered clock ("39'" badge/footer): exact digit observation.
    private func hasClock(_ observations: [String], _ digits: String) -> Bool {
        hasExact(observations, digits)
    }

    /// Finals move behind the live game. Fit both cards and enlarge the small FT caption for Vision.
    private func finalScoreHost(store: ScheduleStore) -> Host {
        Host(root: gamesView(store: store).dynamicTypeSize(.xxLarge), width: 640)
    }

    /// The FT 5-0 compact score under OCR variance: Vision reads the split score as a lone "5"
    /// observation (the 0 glyph does not survive as its own observation at this size), so the FT
    /// token plus that digit is the rendered evidence (paired with clock-absence assertions).
    private func hasFTFiveNil(_ observations: [String]) -> Bool {
        (hasExact(observations, "5") || hasExact(observations, "50")) && hasToken(observations, "ft")
    }

    /// Bounded condition spin over the rendered window (the assertion poll; loader waits remain the
    /// synchronization barriers). Returns the iteration at which the condition first held.
    private func waitRendered(_ window: UIWindow, _ match: ([String]) -> Bool) async -> (found: Bool, atIteration: Int, observations: [String]) {
        var current: [String] = []
        for iteration in 0..<10 {
            current = observations(of: window)
            if match(current) { return (true, iteration, current) }
            try? await Task.sleep(for: .milliseconds(150))
        }
        return (false, 10, current)
    }

    /// Store acceptance: the moment the real store's published state shows the result (score/
    /// status for the target event, or staleness/miss bookkeeping), observed from the store —
    /// never loader transport completion. Returns the acceptance timestamp, or nil on timeout.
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
        let tz = TimeZone.current.identifier
        let locale = Locale.current.identifier
        print("EVIDENCE13 \(test) tz=\(tz) locale=\(locale) \(parts)")
    }

    // MARK: Store builders (real store + real client + gated loader)

    private func removeCache(_ file: URL) {
        try? FileManager.default.removeItem(at: file.deletingLastPathComponent())
    }

    private func seededStore(loader: GatedScheduleLoader, games: [Game], fetchedAt: Date, clock: ManualPlaybackClock) async throws -> (ScheduleStore, URL) {
        let (cache, file) = try await Baseline.seededCache(games: games, fetchedAt: fetchedAt)
        return (Baseline.makeStore(loader: loader, cache: cache, clock: clock), file)
    }

    private func seedGames(kickoff: Date, secondMinute: String = "52'") throws -> [Game] {
        try Baseline.decodedGames(Baseline.soccerPayload(
            kickoff: kickoff,
            bradford: Baseline.bradford(),
            second: Baseline.secondSoccer(minute: secondMinute)))
    }

    /// A started store at the seed baseline (cached launch already completed against the seed
    /// payload), parked poll loop established if `withLease` by the mounted view later.
    private func startedStore(kickoff: Date, loader: GatedScheduleLoader, clock: ManualPlaybackClock) async throws -> (ScheduleStore, URL) {
        await loader.setRoute(matching: Baseline.soccerDiscovery, steps: [.ok(Baseline.soccerPayload(
            kickoff: kickoff, bradford: Baseline.bradford(), second: Baseline.secondSoccer(minute: "52'")))])
        let (store, file) = try await seededStore(
            loader: loader, games: try seedGames(kickoff: kickoff), fetchedAt: Date(), clock: clock)
        await store.start()
        #expect(store.gamesRevision == 1)
        #expect(Baseline.scoreLine(store.game(id: Baseline.bradfordID)) == "39' 0–2 live")
        return (store, file)
    }

    private func wrongTeamsPayload(kickoff: Date) -> Data {
        let wrong = Baseline.EventSpec(
            id: Baseline.bradfordID, awayName: "Wrong City", awayTeamID: "999", awayAbbreviation: "WRG",
            homeName: "Wrongton", homeTeamID: "998", homeAbbreviation: "WRO",
            state: "in", shortDetail: "41'", awayScore: "9", homeScore: "9")
        return Baseline.soccerPayload(kickoff: kickoff, events: [wrong])
    }

    /// Drives the parked manual-clock poll loop until `misses` completed polls have counted for Bradford.
    /// Returns (trigger, accepted): trigger is just before the final deadline advance, accepted is
    /// when the STORE's miss bookkeeping shows the final miss (never loader completion).
    private func driveMisses(store: ScheduleStore, clock: ManualPlaybackClock, misses: Int) async throws -> (trigger: Date, accepted: Date) {
        #expect(await spinUntil { clock.pendingSleeps == 1 }, "poll loop should park; log: \(store.diagnosticLogEntries)")
        var triggerAt = Date()
        var acceptedAt = Date()
        for expected in 2...misses {
            if expected == misses { triggerAt = Date() }
            await clock.advance(by: 30)
            if expected == misses {
                acceptedAt = await waitAccepted { store.consecutiveLiveMisses(for: Baseline.bradfordID) == expected } ?? triggerAt
            } else {
                #expect(await spinUntil { store.consecutiveLiveMisses(for: Baseline.bradfordID) == expected })
            }
            #expect(await spinUntil { clock.pendingSleeps == 1 })
        }
        return (triggerAt, acceptedAt)
    }

    // MARK: Scenario 1 — Bradford correction before the held discovery releases

    /// Cached launch: the snapshot renders first (39′), the mounted real `GamesView` publishes the
    /// hero + lease, the site poll's FT 0–5 correction renders BEFORE the held stale discovery
    /// releases, and after release there is no flashback to live.
    @Test func cachedLaunchRendersFinalCorrectionBeforeHeldDiscoveryReleases() async throws {
        let kickoff = Baseline.soccerKickoff()
        let loader = GatedScheduleLoader(payload: Baseline.emptyHeader)
        await Baseline.installCollegeFootballRoute(on: loader)
        await loader.setRoute(matching: Baseline.soccerDiscovery, steps: [.ok(Baseline.soccerPayload(
            kickoff: kickoff, bradford: Baseline.bradford(minute: "66'"),
            second: Baseline.secondSoccer(minute: "55'", awayScore: "2", homeScore: "1")))])
        await loader.setRoute(matching: Baseline.soccerSiteLeague, steps: [.ok(Baseline.soccerSitePayload(
            kickoff: kickoff, events: [Baseline.bradford(state: "post", minute: "FT", awayScore: "5")]))])
        let clock = ManualPlaybackClock()
        let (store, file) = try await seededStore(
            loader: loader, games: try seedGames(kickoff: kickoff), fetchedAt: Date().addingTimeInterval(-600), clock: clock)
        defer { removeCache(file) }
        defer { Task { await loader.stopHolding(); await loader.releaseHeld() } }

        await loader.hold(matching: Baseline.soccerDiscovery)
        let launch = Task { await store.start() }
        #expect(await spinUntil { store.hasLoaded && store.gamesRevision == 1 })
        #expect(await spinUntil { await loader.startedCount(matching: Baseline.soccerDiscovery) == 1 })

        // Hold the site leg too, so the cached render is observable before any correction lands.
        await loader.holdAdditional(matching: Baseline.soccerSiteLeague)
        let host = finalScoreHost(store: store)
        defer { host.teardown() }
        await host.settle()
        let cachedRender = await waitRendered(host.window) { hasClock($0, "39") && hasScore($0, away: "2", home: "0") }
        #expect(cachedRender.found, "cached 39' 2-0 should render first; saw: \(cachedRender.observations)")
        #expect(await spinUntil { store.heroTargetIDs.contains(Baseline.bradfordID) },
                "mounted GamesView must publish the hero target through real wiring")
        try await loader.waitForStarted(matching: Baseline.soccerSiteLeague, count: 1)
        #expect(await loader.startedCount(matching: Baseline.soccerDiscovery) == 1)

        // Release only the site leg: the FT correction must render while discovery is still held.
        let triggerAt = Date()
        await loader.releaseHeld(matching: Baseline.soccerSiteLeague)
        try await loader.waitForCompleted(matching: Baseline.soccerSiteLeague, count: 1)
        // Accepted = the store publishes the final 5-away copy (transport completion is only the barrier).
        let acceptedAt = await waitAccepted {
            store.game(id: Baseline.bradfordID)?.status.state == .final && store.game(id: Baseline.bradfordID)?.away.score == "5"
        } ?? triggerAt
        let corrected = await waitRendered(host.window) { hasFTFiveNil($0) }
        let renderedAt = Date()
        #expect(corrected.found, "FT 5-0 must render before discovery release; saw: \(corrected.observations)")
        let beforeRelease = observations(of: host.window)
        #expect(!hasClock(beforeRelease, "39"), "cached live clock 39' must be gone after FT; saw: \(beforeRelease)")
        #expect(hasToken(beforeRelease, "epl2games"), "league row with 2 games must render; saw: \(beforeRelease)")
        #expect(store.isRefreshing, "discovery still in flight while FT already renders")

        await loader.stopHolding()
        await loader.releaseHeld(matching: Baseline.soccerDiscovery)
        await launch.value
        let afterRelease = await waitRendered(host.window) { hasFTFiveNil($0) && hasClock($0, "55") }
        #expect(afterRelease.found, "second game discovery update must render after release; saw: \(afterRelease.observations)")
        #expect(!hasClock(afterRelease.observations, "39"))
        #expect(!hasClock(afterRelease.observations, "66"), "no flashback to the stale live discovery copy")

        let siteCount = await loader.startedCount(matching: Baseline.soccerSiteLeague)
        let discoveryCount = await loader.startedCount(matching: Baseline.soccerDiscovery)
        evidence("cachedLaunch", "acceptedMs=\(Int(acceptedAt.timeIntervalSince(triggerAt) * 1000)) renderedMs=\(Int(renderedAt.timeIntervalSince(triggerAt) * 1000)) siteStarted=\(siteCount) discoveryStarted=\(discoveryCount) rev=\(store.gamesRevision)")
        #expect(siteCount == 1)
        #expect(discoveryCount == 1)
    }

    /// Foreground below the 300 s threshold: poll-only path (no discovery), hero FT renders.
    @Test func foregroundBelowThresholdRendersFinalWithoutDiscovery() async throws {
        let kickoff = Baseline.soccerKickoff()
        let loader = GatedScheduleLoader(payload: Baseline.emptyHeader)
        await Baseline.installCollegeFootballRoute(on: loader)
        let clock = ManualPlaybackClock()
        let (store, file) = try await startedStore(kickoff: kickoff, loader: loader, clock: clock)
        defer { removeCache(file) }
        await loader.setRoute(matching: Baseline.soccerSiteLeague, steps: [.ok(Baseline.soccerSitePayload(
            kickoff: kickoff, events: [Baseline.bradford(), Baseline.secondSoccer(minute: "52'")]))])
        let host = finalScoreHost(store: store)
        defer { host.teardown() }
        await host.settle()
        #expect(await spinUntil { store.heroTargetIDs.contains(Baseline.bradfordID) })
        #expect(await spinUntil { clock.pendingSleeps == 1 })
        let discoveryBaseline = await loader.startedCount(matching: Baseline.soccerDiscovery)
        let siteBaseline = await loader.startedCount(matching: Baseline.soccerSiteLeague)

        await loader.setRoute(matching: Baseline.soccerSiteLeague, steps: [.ok(Baseline.soccerSitePayload(
            kickoff: kickoff, events: [Baseline.bradford(state: "post", minute: "FT", awayScore: "5")]))])
        let seam = Date().addingTimeInterval(-299)
        store.setLastFullFetchForTesting(seam)
        let triggerAt = Date()
        await store.handleScenePhase(.active)
        try await loader.waitForCompleted(matching: Baseline.soccerSiteLeague, count: siteBaseline + 1)
        let acceptedAt = await waitAccepted {
            store.game(id: Baseline.bradfordID)?.status.state == .final && store.game(id: Baseline.bradfordID)?.away.score == "5"
        } ?? triggerAt
        let rendered = await waitRendered(host.window) { hasFTFiveNil($0) }
        let renderedAt = Date()
        #expect(rendered.found, "FT must render on foreground <300s; saw: \(rendered.observations)")
        #expect(!hasClock(rendered.observations, "39"))
        #expect(await loader.startedCount(matching: Baseline.soccerDiscovery) == discoveryBaseline)
        #expect(store.lastFullFetch == seam)
        evidence("foreground299", "acceptedMs=\(Int(acceptedAt.timeIntervalSince(triggerAt) * 1000)) renderedMs=\(Int(renderedAt.timeIntervalSince(triggerAt) * 1000)) site=\(siteBaseline)->\(siteBaseline + 1) discoveryDelta=0")
    }

    /// Foreground at the 300 s threshold: full refresh path, hero FT renders beside held discovery,
    /// no flashback after release.
    @Test func foregroundAtThresholdRendersFinalBesideHeldDiscovery() async throws {
        let kickoff = Baseline.soccerKickoff()
        let loader = GatedScheduleLoader(payload: Baseline.emptyHeader)
        await Baseline.installCollegeFootballRoute(on: loader)
        let clock = ManualPlaybackClock()
        let (store, file) = try await startedStore(kickoff: kickoff, loader: loader, clock: clock)
        defer { removeCache(file) }
        defer { Task { await loader.stopHolding(); await loader.releaseHeld() } }
        await loader.setRoute(matching: Baseline.soccerSiteLeague, steps: [.ok(Baseline.soccerSitePayload(
            kickoff: kickoff, events: [Baseline.bradford(), Baseline.secondSoccer(minute: "52'")]))])
        let host = finalScoreHost(store: store)
        defer { host.teardown() }
        await host.settle()
        #expect(await spinUntil { store.heroTargetIDs.contains(Baseline.bradfordID) })
        #expect(await spinUntil { clock.pendingSleeps == 1 })
        let discoveryBaseline = await loader.startedCount(matching: Baseline.soccerDiscovery)
        let siteBaseline = await loader.startedCount(matching: Baseline.soccerSiteLeague)

        await loader.setRoute(matching: Baseline.soccerSiteLeague, steps: [.ok(Baseline.soccerSitePayload(
            kickoff: kickoff, events: [Baseline.bradford(state: "post", minute: "FT", awayScore: "5")]))])
        await loader.setRoute(matching: Baseline.soccerDiscovery, steps: [.ok(Baseline.soccerPayload(
            kickoff: kickoff, bradford: Baseline.bradford(minute: "66'"), second: Baseline.secondSoccer(minute: "55'")))])
        store.setLastFullFetchForTesting(Date().addingTimeInterval(-300))
        await loader.hold(matching: Baseline.soccerDiscovery)
        let triggerAt = Date()
        let foreground = Task { await store.handleScenePhase(.active) }
        try await loader.waitForStarted(matching: Baseline.soccerDiscovery, count: discoveryBaseline + 1)
        try await loader.waitForCompleted(matching: Baseline.soccerSiteLeague, count: siteBaseline + 1)
        let acceptedAt = await waitAccepted {
            store.game(id: Baseline.bradfordID)?.status.state == .final && store.game(id: Baseline.bradfordID)?.away.score == "5"
        } ?? triggerAt
        let rendered = await waitRendered(host.window) { hasFTFiveNil($0) }
        let renderedAt = Date()
        #expect(rendered.found, "FT must render while discovery held at >=300s; saw: \(rendered.observations)")
        #expect(!hasClock(rendered.observations, "39"), "no live clock remains while FT renders")
        #expect(hasToken(rendered.observations, "epl2games"), "league row must render before release")
        #expect(store.isRefreshing)

        await loader.stopHolding()
        await loader.releaseHeld()
        try await loader.waitForCompleted(matching: Baseline.soccerDiscovery, count: discoveryBaseline + 1)
        await foreground.value
        #expect(await spinUntil { !store.isRefreshing })
        let settled = await waitRendered(host.window) { hasFTFiveNil($0) && hasClock($0, "55") }
        #expect(settled.found, "after release: FT retained, second game updated; saw: \(settled.observations)")
        #expect(!hasClock(settled.observations, "66"))
        #expect(!hasClock(settled.observations, "39"))
        evidence("foreground300", "acceptedMs=\(Int(acceptedAt.timeIntervalSince(triggerAt) * 1000)) renderedMs=\(Int(renderedAt.timeIntervalSince(triggerAt) * 1000)) siteDelta=1 discoveryDelta=1")
    }

    /// Pull-to-refresh (the real `.refreshable` path first, falling back to the exact closure it
    /// invokes): clock-only site update renders before the held stale discovery releases.
    @Test func pullToRefreshRendersClockOnlyUpdateBeforeHeldDiscovery() async throws {
        let kickoff = Baseline.soccerKickoff()
        let loader = GatedScheduleLoader(payload: Baseline.emptyHeader)
        await Baseline.installCollegeFootballRoute(on: loader)
        let clock = ManualPlaybackClock()
        let (store, file) = try await startedStore(kickoff: kickoff, loader: loader, clock: clock)
        defer { removeCache(file) }
        defer { Task { await loader.stopHolding(); await loader.releaseHeld() } }
        await loader.setRoute(matching: Baseline.soccerSiteLeague, steps: [.ok(Baseline.soccerSitePayload(
            kickoff: kickoff, events: [Baseline.bradford(), Baseline.secondSoccer(minute: "52'")]))])
        let host = Host(root: gamesView(store: store))
        defer { host.teardown() }
        await host.settle()
        #expect(await spinUntil { store.heroTargetIDs.contains(Baseline.bradfordID) })
        #expect(await spinUntil { clock.pendingSleeps == 1 })
        let discoveryBaseline = await loader.startedCount(matching: Baseline.soccerDiscovery)
        let siteBaseline = await loader.startedCount(matching: Baseline.soccerSiteLeague)

        await loader.setRoute(matching: Baseline.soccerSiteLeague, steps: [.ok(Baseline.soccerSitePayload(
            kickoff: kickoff, events: [Baseline.bradford(minute: "68'"), Baseline.secondSoccer(minute: "70'")]))])
        await loader.setRoute(matching: Baseline.soccerDiscovery, steps: [.ok(Baseline.soccerPayload(
            kickoff: kickoff, bradford: Baseline.bradford(minute: "66'"),
            second: Baseline.secondSoccer(minute: "55'", awayScore: "2", homeScore: "1")))])
        await loader.hold(matching: Baseline.soccerDiscovery)

        // Real refreshable path: activate the hosted scroll view's refresh control. The trigger
        // timestamp is captured BEFORE the control event, and the fallback task is only started
        // when the control did not start a refresh (a redundant store.refresh() would no-op on
        // the isRefreshing guard and must never be awaited as if it waited for discovery).
        let triggerAt = Date()
        var triggeredViaControl = false
        if let scrollView = findRefreshScrollView(host.window) {
            scrollView.refreshControl?.beginRefreshing()
            scrollView.refreshControl?.sendActions(for: .valueChanged)
            triggeredViaControl = await spinUntil { await loader.startedCount(matching: Baseline.soccerDiscovery) == discoveryBaseline + 1 }
        }
        var pullTask: Task<Void, Never>?
        if !triggeredViaControl {
            pullTask = Task { await store.refresh() }
            #expect(await spinUntil { await loader.startedCount(matching: Baseline.soccerDiscovery) == discoveryBaseline + 1 },
                    "refresh must start discovery (control or store.refresh fallback)")
        }
        try await loader.waitForCompleted(matching: Baseline.soccerSiteLeague, count: siteBaseline + 1)
        // Accepted = the store publishes the 68' clock copy.
        let acceptedAt = await waitAccepted { store.game(id: Baseline.bradfordID)?.status.shortDetail == "68'" } ?? triggerAt
        let rendered = await waitRendered(host.window) { hasClock($0, "68") && hasScore($0, away: "2", home: "0") }
        let renderedAt = Date()
        #expect(rendered.found, "clock-only 68' must render before discovery release; saw: \(rendered.observations)")
        #expect(!hasClock(rendered.observations, "66"))

        await loader.stopHolding()
        await loader.releaseHeld()
        // Post-release absence assertions only after discovery has actually completed and merged:
        // transport-completion barrier for the held leg + refresh finished + fallback task drained.
        try await loader.waitForCompleted(matching: Baseline.soccerDiscovery, count: discoveryBaseline + 1)
        #expect(await spinUntil { !store.isRefreshing })
        await pullTask?.value
        // The site payload covered BOTH games (68'/70'), so both accepted clocks survive discovery.
        let settled = await waitRendered(host.window) { hasClock($0, "68") && hasClock($0, "70") }
        #expect(settled.found, "accepted 68'/70' must survive discovery; saw: \(settled.observations)")
        #expect(!hasClock(settled.observations, "66"))
        #expect(!hasClock(settled.observations, "55"))
        evidence("pullToRefresh", "viaControl=\(triggeredViaControl) acceptedMs=\(Int(acceptedAt.timeIntervalSince(triggerAt) * 1000)) renderedMs=\(Int(renderedAt.timeIntervalSince(triggerAt) * 1000)) siteDelta=1 discoveryDelta=1")
    }

    private func findRefreshScrollView(_ view: UIView) -> UIScrollView? {
        if let scroll = view as? UIScrollView, scroll.refreshControl != nil { return scroll }
        for sub in view.subviews {
            if let found = findRefreshScrollView(sub) { return found }
        }
        return nil
    }

    // MARK: Scenario 2 — kickoff, delayed, Live-only, recovery (rendered)

    /// Kickoff without input: pinned feed clock crosses kickoff under the mounted screen; the real
    /// view republishes the hero target and the live score treatment renders.
    @Test func kickoffWithoutInputStartsLiveTreatment() async throws {
        // Kickoff 10 minutes of real time ahead, so the store's real-now poll targeting (15-minute
        // window) is in play exactly as in production; only the pinned FEED clock crosses kickoff.
        let kickoff = Date().addingTimeInterval(600)
        let day: ScheduleDay = Calendar.current.isDateInToday(kickoff) ? .today : .tomorrow
        let scheduledPayload = Baseline.soccerPayload(kickoff: kickoff, events: [
            Baseline.bradford(state: "pre", minute: "", awayScore: "", homeScore: "")
        ])
        let scheduledGames = try Baseline.decodedGames(scheduledPayload)
        let loader = GatedScheduleLoader(payload: Baseline.emptyHeader)
        await loader.setRoute(matching: Baseline.soccerSiteLeague, steps: [.ok(Baseline.soccerSitePayload(
            kickoff: kickoff, events: [Baseline.bradford(state: "pre", minute: "", awayScore: "", homeScore: "")]))])
        let clock = ManualPlaybackClock()
        let store = ScheduleStore(
            previewGames: scheduledGames, feedNow: kickoff.addingTimeInterval(-600),
            client: ESPNScheduleClient(loader: loader, sleep: { _ in }),
            sleep: { try await clock.sleep($0) }, elapsed: { clock.now })
        defer { Task { await loader.stopHolding(); await loader.releaseHeld() } }
        let host = Host(root: gamesView(store: store, day: day))
        defer { host.teardown() }
        await host.settle()
        #expect(await spinUntil { clock.pendingSleeps == 1 }, "lease poll loop should park before kickoff")
        let beforeKickoff = observations(of: host.window)
        #expect(store.heroTargetIDs.isEmpty, "future kickoff is Featured but not a hero target")
        let startTimeToken = normalized(scheduledGames[0].startDate.formatted(date: .omitted, time: .shortened))
        #expect(hasToken(beforeKickoff, startTimeToken), "scheduled start time must render before kickoff; saw: \(beforeKickoff)")
        let siteBaseline = await loader.startedCount(matching: Baseline.soccerSiteLeague)

        // Kickoff passes with no user input: only the injected feed clock moves.
        await loader.setRoute(matching: Baseline.soccerSiteLeague, steps: [.ok(Baseline.soccerSitePayload(
            kickoff: kickoff, events: [Baseline.bradford(state: "in", minute: "1'", awayScore: "0", homeScore: "0")]))])
        let triggerAt = Date()
        store.setPinnedFeedNowForTesting(kickoff.addingTimeInterval(60))
        let published = await spinUntil { store.heroTargetIDs.contains(Baseline.bradfordID) }
        #expect(published, "kickoff crossing must publish the hero through the mounted GamesView")
        // Accepted = the store publishes the live copy for the game.
        let acceptedAt = await waitAccepted { store.game(id: Baseline.bradfordID)?.status.state == .live } ?? triggerAt
        let rendered = await waitRendered(host.window) { hasScore($0, away: "0", home: "0") }
        let renderedAt = Date()
        #expect(rendered.found, "live 0-0 score must render after kickoff without input; saw: \(rendered.observations)")
        #expect(!hasToken(rendered.observations, startTimeToken), "scheduled start-time treatment must be replaced by live score")
        let siteCount = await loader.startedCount(matching: Baseline.soccerSiteLeague)
        #expect(siteCount > siteBaseline, "kickoff hero poll must reach the loader")
        evidence("kickoff", "heroPublished=\(published) site=\(siteBaseline)->\(siteCount) acceptedMs=\(Int(acceptedAt.timeIntervalSince(triggerAt) * 1000)) renderedMs=\(Int(renderedAt.timeIntervalSince(triggerAt) * 1000))")
    }

    /// Three valid misses render "Update delayed" (no live clock, no fabricated running clock) on
    /// the still-reachable favorite hero; a later healthy poll recovers with no manual intervention.
    @Test func threeMissesRenderUpdateDelayedForFavoriteThenHealthyScoreReturns() async throws {
        let kickoff = Baseline.soccerKickoff()
        let loader = GatedScheduleLoader(payload: Baseline.emptyHeader)
        await Baseline.installCollegeFootballRoute(on: loader)
        let clock = ManualPlaybackClock()
        let single = try Baseline.decodedGames(Baseline.soccerPayload(kickoff: kickoff, events: [Baseline.bradford()]))
        await loader.setRoute(matching: Baseline.soccerDiscovery, steps: [.ok(Baseline.soccerPayload(kickoff: kickoff, events: [Baseline.bradford()]))])
        let (store, file) = try await seededStore(loader: loader, games: single, fetchedAt: Date(), clock: clock)
        defer { removeCache(file) }
        await store.start()
        await loader.setRoute(matching: Baseline.soccerSiteLeague, steps: [.ok(wrongTeamsPayload(kickoff: kickoff))])
        let favorite = FavoriteTeam(key: single[0].home.key, displayName: single[0].home.displayName, abbreviation: single[0].home.abbreviation)
        let host = Host(root: gamesView(store: store, preferences: Preferences(favoriteTeams: [favorite])))
        defer { host.teardown() }
        await host.settle()
        #expect(await spinUntil { store.heroTargetIDs.contains(Baseline.bradfordID) })

        let (missTriggerAt, missAcceptedAt) = try await driveMisses(store: store, clock: clock, misses: 3)
        #expect(store.staleLiveGameIDs.contains(Baseline.bradfordID))
        let delayed = await waitRendered(host.window) { hasToken($0, "updatedelayed") }
        let delayedRenderedAt = Date()
        #expect(delayed.found, "\"Update delayed\" must render after 3 misses; saw: \(delayed.observations)")
        #expect(!hasClock(delayed.observations, "39"), "no live badge clock while delayed")
        #expect(hasScore(delayed.observations, away: "2", home: "0"), "cached score stays rendered while delayed; saw: \(delayed.observations)")
        #expect(hasToken(delayed.observations, "bra"), "delayed favorite hero remains rendered/reachable")
        #expect(store.heroTargetIDs.contains(Baseline.bradfordID), "delayed favorite remains a hero target")

        await loader.setRoute(matching: Baseline.soccerSiteLeague, steps: [.ok(Baseline.soccerSitePayload(
            kickoff: kickoff, events: [Baseline.bradford(minute: "41'", awayScore: "3")]))])
        let recoveryTriggerAt = Date()
        await clock.advance(by: 30)
        let recoveryAcceptedAt = await waitAccepted {
            store.consecutiveLiveMisses(for: Baseline.bradfordID) == 0 && store.game(id: Baseline.bradfordID)?.status.shortDetail == "41'"
        } ?? recoveryTriggerAt
        let recovered = await waitRendered(host.window) { hasClock($0, "41") && hasScore($0, away: "3", home: "0") }
        let recoveredRenderedAt = Date()
        #expect(recovered.found, "healthy 41' 3-0 must return without manual intervention; saw: \(recovered.observations)")
        let afterRecovery = observations(of: host.window)
        #expect(!hasToken(afterRecovery, "updatedelayed"))
        #expect(store.consecutiveLiveMisses(for: Baseline.bradfordID) == 0)
        evidence("delayedFavoriteRecovery", "missAcceptedMs=\(Int(missAcceptedAt.timeIntervalSince(missTriggerAt) * 1000)) delayedRenderedMs=\(Int(delayedRenderedAt.timeIntervalSince(missTriggerAt) * 1000)) recoveryAcceptedMs=\(Int(recoveryAcceptedAt.timeIntervalSince(recoveryTriggerAt) * 1000)) recoveryRenderedMs=\(Int(recoveredRenderedAt.timeIntervalSince(recoveryTriggerAt) * 1000)) siteStarted=\(await loader.startedCount(matching: Baseline.soccerSiteLeague)) rev=\(store.gamesRevision)")
    }

    /// Live-only removes the delayed presentation while recovery requests keep counting; the healthy
    /// score returns to the filtered screen on its own.
    @Test func liveOnlyHidesDelayedWhileRecoveryRequestsContinue() async throws {
        let kickoff = Baseline.soccerKickoff()
        let loader = GatedScheduleLoader(payload: Baseline.emptyHeader)
        await Baseline.installCollegeFootballRoute(on: loader)
        let clock = ManualPlaybackClock()
        let single = try Baseline.decodedGames(Baseline.soccerPayload(kickoff: kickoff, events: [Baseline.bradford()]))
        await loader.setRoute(matching: Baseline.soccerDiscovery, steps: [.ok(Baseline.soccerPayload(kickoff: kickoff, events: [Baseline.bradford()]))])
        let (store, file) = try await seededStore(loader: loader, games: single, fetchedAt: Date(), clock: clock)
        defer { removeCache(file) }
        await store.start()
        await loader.setRoute(matching: Baseline.soccerSiteLeague, steps: [.ok(wrongTeamsPayload(kickoff: kickoff))])
        let host = Host(root: gamesView(store: store, filter: FeedFilter(liveOnly: true)))
        defer { host.teardown() }
        await host.settle()
        // Positive presence FIRST: the healthy live game renders under Live-only before any miss
        // (misses do not rewrite the stored game, so this holds until staleness removes it).
        let present = await waitRendered(host.window) { hasScore($0, away: "2", home: "0") && hasClock($0, "39") }
        #expect(present.found, "healthy live presentation must render under Live-only before misses; saw: \(present.observations)")

        let (missTriggerAt, missAcceptedAt) = try await driveMisses(store: store, clock: clock, misses: 3)
        #expect(store.staleLiveGameIDs.contains(Baseline.bradfordID))
        let disappeared = await waitRendered(host.window) { !hasScore($0, away: "2", home: "0") && !hasClock($0, "39") }
        let disappearedAt = Date()
        #expect(disappeared.found, "Live-only must remove the delayed presentation; saw: \(disappeared.observations)")
        let hidden = disappeared.observations
        #expect(!hasToken(hidden, "updatedelayed"))
        let siteAfterMisses = await loader.startedCount(matching: Baseline.soccerSiteLeague)
        #expect(siteAfterMisses >= 3)

        // Recovery requests continue behind the filter (pollingGames demand is stale-agnostic).
        await clock.advance(by: 30)
        #expect(await spinUntil { await loader.startedCount(matching: Baseline.soccerSiteLeague) == siteAfterMisses + 1 })

        await loader.setRoute(matching: Baseline.soccerSiteLeague, steps: [.ok(Baseline.soccerSitePayload(
            kickoff: kickoff, events: [Baseline.bradford(minute: "41'", awayScore: "3")]))])
        let recoveryTriggerAt = Date()
        await clock.advance(by: 30)
        let recoveryAcceptedAt = await waitAccepted {
            store.game(id: Baseline.bradfordID)?.status.shortDetail == "41'" && !store.staleLiveGameIDs.contains(Baseline.bradfordID)
        } ?? recoveryTriggerAt
        let recovered = await waitRendered(host.window) { hasClock($0, "41") && hasScore($0, away: "3", home: "0") }
        let recoveredRenderedAt = Date()
        #expect(recovered.found, "healthy score must return to the Live-only screen unaided; saw: \(recovered.observations)")
        evidence("liveOnlyRecovery", "missAcceptedMs=\(Int(missAcceptedAt.timeIntervalSince(missTriggerAt) * 1000)) disappearedMs=\(Int(disappearedAt.timeIntervalSince(missTriggerAt) * 1000)) recoveryAcceptedMs=\(Int(recoveryAcceptedAt.timeIntervalSince(recoveryTriggerAt) * 1000)) recoveryRenderedMs=\(Int(recoveredRenderedAt.timeIntervalSince(recoveryTriggerAt) * 1000)) siteAtDelayed=\(siteAfterMisses) siteFinal=\(await loader.startedCount(matching: Baseline.soccerSiteLeague))")
    }

    // MARK: Scenario 3 — non-scoreboard path unchanged (rendered)

    /// Unverified soccer slug: the header poll path (never a site URL) drives a rendered clock change.
    @Test func unverifiedSlugRendersHeaderPollClockChange() async throws {
        let kickoff = Baseline.utcSafeKickoff()
        let league = League(id: "soccer/uefa.champions_league", sport: .soccer, slug: "uefa.champions_league", name: "Champions League", abbreviation: "UCL")
        func competitor(_ teamID: String, name: String, score: String, isHome: Bool) -> Competitor {
            Competitor(
                key: TeamKey(leagueID: league.id, teamID: teamID), displayName: name, shortName: name, abbreviation: name,
                location: nil, colorHex: nil, alternateColorHex: nil, logoURL: nil, logoDarkURL: nil, score: score, isHome: isHome)
        }
        let cached = Game(
            id: "7042", league: league, startDate: kickoff,
            name: "Away Club at Home Club", shortName: "AWY @ HOM",
            status: GameStatus(state: .live, shortDetail: "39'", detail: "39'"),
            away: competitor("11", name: "Away Club", score: "0", isHome: false),
            home: competitor("22", name: "Home Club", score: "1", isHome: true),
            broadcasts: [])
        let headerPayload = Baseline.header(
            sport: "soccer", slug: "uefa.champions_league", leagueName: "Champions League", abbreviation: "UCL",
            kickoff: kickoff, events: [
                Baseline.EventSpec(id: "7042", awayName: "Away Club", awayTeamID: "11", awayAbbreviation: "AWY", homeName: "Home Club", homeTeamID: "22", homeAbbreviation: "HOM", state: "in", shortDetail: "40'", awayScore: "0", homeScore: "1")
            ])
        let seedHeaderPayload = Baseline.header(
            sport: "soccer", slug: "uefa.champions_league", leagueName: "Champions League", abbreviation: "UCL",
            kickoff: kickoff, events: [
                Baseline.EventSpec(id: "7042", awayName: "Away Club", awayTeamID: "11", awayAbbreviation: "AWY", homeName: "Home Club", homeTeamID: "22", homeAbbreviation: "HOM", state: "in", shortDetail: "39'", awayScore: "0", homeScore: "1")
            ])
        let loader = GatedScheduleLoader(payload: Baseline.emptyHeader)
        await loader.setRoute(matching: "league=uefa.champions_league", steps: [.ok(headerPayload)])
        await loader.setRoute(matching: Baseline.soccerDiscovery, steps: [.ok(seedHeaderPayload)])
        let clock = ManualPlaybackClock()
        let (store, file) = try await seededStore(loader: loader, games: [cached], fetchedAt: Date(), clock: clock)
        defer { removeCache(file) }
        await store.start()
        let triggerAt = Date()
        let host = Host(root: gamesView(store: store))
        defer { host.teardown() }
        await host.settle()
        #expect(await spinUntil { store.heroTargetIDs.contains("7042") })
        // Accepted = the store publishes the header poll's 40' copy (transport barrier only).
        let acceptedAt = await waitAccepted { store.game(id: "7042")?.status.shortDetail == "40'" } ?? triggerAt
        let rendered = await waitRendered(host.window) { hasClock($0, "40") && hasScore($0, away: "0", home: "1") }
        let renderedAt = Date()
        #expect(rendered.found, "header-path 40' 0-1 must render; saw: \(rendered.observations)")
        #expect(!hasClock(rendered.observations, "39"))
        let urls = await loader.startedURLs
        #expect(urls.contains { $0.contains("league=uefa.champions_league") })
        #expect(!urls.contains { $0.contains("uefa.champions_league/scoreboard") }, "unverified slug must never use a site-scoreboard URL; saw: \(urls)")
        evidence("unverifiedSlug", "acceptedMs=\(Int(acceptedAt.timeIntervalSince(triggerAt) * 1000)) renderedMs=\(Int(renderedAt.timeIntervalSince(triggerAt) * 1000)) pollUrls=\(urls.filter { $0.contains("uefa") }.count) siteUrls=0")
    }
}
