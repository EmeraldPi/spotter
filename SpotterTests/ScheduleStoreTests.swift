import ESPNClient
import Foundation
import SpotterModels
import SpotterNetworking
import Storage
import Testing
@testable import Spotter

/// Suspends every request until `open()`.
private actor SuspendingLoader: HTTPDataLoading {
    private let gate = Gate()
    var entered: Int { get async { await gate.entered } }
    func open() async { await gate.open() }

    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        await gate.pass()
        throw URLError(.notConnectedToInternet)
    }
    func download(for request: URLRequest) async throws -> (URL, HTTPURLResponse) {
        await gate.pass()
        throw URLError(.notConnectedToInternet)
    }
    func bytes(for request: URLRequest) async throws -> (HTTPByteStream, HTTPURLResponse) {
        await gate.pass()
        throw URLError(.notConnectedToInternet)
    }
}

@MainActor
struct ScheduleStoreTests {
    @Test func hasLoadedAfterCacheReadBeforeNetworkRefreshFinishes() async throws {
        let file = URL.temporaryDirectory.appending(path: "SpotterTests-\(UUID().uuidString)/schedule.json")
        let cache = JSONFileStore<ScheduleSnapshot>(fileURL: file)
        try await cache.save(ScheduleSnapshot(fetchedAt: .now, games: Array(PreviewData.games.prefix(2))))
        let loader = SuspendingLoader()
        let store = ScheduleStore(client: ESPNScheduleClient(loader: loader), cache: cache)
        #expect(!store.hasLoaded)

        let start = Task { await store.start() }
        while await loader.entered == 0 { await Task.yield() }
        #expect(store.hasLoaded)
        #expect(store.games.count == 2)
        await loader.open()
        await start.value
    }

    @Test func gamesRevisionAdvancesForAcceptedCacheFullAndLiveUpdates() async throws {
        // Preview seed.
        let h = ScheduleLeaseHarness()
        #expect(h.store.gamesRevision == 1)
        #expect(ScheduleStore(previewGames: []).gamesRevision == 0)

        // Full refresh with different data.
        await h.store.refresh()
        #expect(h.store.gamesRevision == 2)

        // Live poll with a score/clock change.
        let owner = UUID()
        let live = ScheduleLeaseHarness()
        let seeded = live.store.gamesRevision
        live.store.setLiveContentVisible(true, owner: owner)
        await live.clock.advance(by: 30)
        await settle(400)
        #expect(live.store.gamesRevision == seeded + 1)
        live.store.setLiveContentVisible(false, owner: owner)

        // Cache load.
        let file = URL.temporaryDirectory.appending(path: "SpotterTests-\(UUID().uuidString)/schedule.json")
        let cache = JSONFileStore<ScheduleSnapshot>(fileURL: file)
        try await cache.save(ScheduleSnapshot(fetchedAt: .now, games: Array(PreviewData.games.prefix(2))))
        let loader = SuspendingLoader()
        let store = ScheduleStore(client: ESPNScheduleClient(loader: loader), cache: cache)
        let start = Task { await store.start() }
        while await loader.entered == 0 { await Task.yield() }
        #expect(store.gamesRevision == 1)
        await loader.open()
        await start.value
    }

    @Test func gamesRevisionIgnoresNoOpFailedAndCancelledUpdates() async throws {
        // Identical data: a second full refresh of the same payload changes nothing.
        let h = ScheduleLeaseHarness()
        await h.store.refresh()
        let afterFirst = h.store.gamesRevision
        await h.store.refresh()
        #expect(h.store.gamesRevision == afterFirst)

        // Failed refresh (offline loader) keeps the cached games and the revision.
        let file = URL.temporaryDirectory.appending(path: "SpotterTests-\(UUID().uuidString)/schedule.json")
        let cache = JSONFileStore<ScheduleSnapshot>(fileURL: file)
        try await cache.save(ScheduleSnapshot(fetchedAt: .now, games: Array(PreviewData.games.prefix(2))))
        let loader = SuspendingLoader()
        let store = ScheduleStore(client: ESPNScheduleClient(loader: loader), cache: cache)
        await loader.open()
        await store.start()
        #expect(store.gamesRevision == 1)
        #expect(store.refreshProblem != nil)

        // A cancelled live tick (last owner leaves mid-fetch) publishes nothing.
        let owner = UUID()
        let c = ScheduleLeaseHarness()
        c.store.setLiveContentVisible(true, owner: owner)
        await c.loader.hold()
        await c.clock.advance(by: 30)
        await settle(400)
        let before = c.store.gamesRevision
        c.store.setLiveContentVisible(false, owner: owner)
        await c.loader.stopHolding()
        await c.loader.releaseHeld()
        await settle(400)
        #expect(c.store.gamesRevision == before)

        // A stale tick superseded by a newer full refresh publishes nothing either.
        let s = ScheduleLeaseHarness()
        s.store.setLiveContentVisible(true, owner: owner)
        await s.loader.hold()
        await s.clock.advance(by: 30)
        await settle(400)
        await s.loader.setPayload(ScheduleLeaseHarness.fixture("header-soccer-discovery"))
        await s.loader.stopHolding()
        await s.store.refresh()
        let afterRefresh = s.store.gamesRevision
        await s.loader.releaseHeld()
        await settle(400)
        #expect(s.store.gamesRevision == afterRefresh)
        s.store.setLiveContentVisible(false, owner: owner)
    }

    @Test func cancelledFullRefreshPublishesNothingAndKeepsRevision() async {
        let h = ScheduleLeaseHarness()
        let games = h.store.games
        let revision = h.store.gamesRevision
        await h.loader.hold()
        let task = Task { await h.store.refresh() }
        while await h.loader.entered == 0 { await Task.yield() }
        task.cancel()
        await h.loader.stopHolding()
        await h.loader.releaseHeld()
        await task.value
        #expect(h.store.games == games)
        #expect(h.store.gamesRevision == revision)
        #expect(h.store.isRefreshing == false)
    }
}
