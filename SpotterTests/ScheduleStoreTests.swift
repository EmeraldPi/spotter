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
}
