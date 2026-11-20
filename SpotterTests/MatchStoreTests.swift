import Foundation
import Matching
import Observation
import SpotterModels
import Storage
import Testing
@testable import Spotter

@MainActor
private final class CallCounter {
    var value = 0
    func bump() { value += 1 }
}

@MainActor
struct MatchStoreTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let sourceID = SourceID.new()

    private func tempFile() -> URL {
        URL.temporaryDirectory.appending(path: "SpotterTests-\(UUID().uuidString)/overrides.json")
    }

    private func makeStore(file: URL? = nil) -> (MatchStore, URL) {
        let file = file ?? tempFile()
        let now = now
        return (MatchStore(store: JSONFileStore(fileURL: file), now: { now }), file)
    }

    private var games: [Game] { PreviewData.games }

    private func channel(_ key: String) -> Channel {
        Channel(
            id: ChannelID(sourceID: sourceID, key: key), sourceID: sourceID, name: "ESPN \(key)",
            normalizedName: "espn \(key)", streamURL: URL(string: "http://stream.example.com/\(key).ts")!)
    }

    private func content() -> [SourceContent] {
        [SourceContent(
            sourceID: sourceID, sourceName: "Home", order: 0, channels: [channel("1"), channel("2")],
            guideChannelIDs: [], programmes: [])]
    }

    private func streamMatch(_ key: String) -> StreamMatch {
        StreamMatch(
            channel: channel(key), sourceName: "Home", sourceOrder: 0, kind: .broadcast, score: 100,
            network: NetworkRef(key: "espn", displayName: "ESPN"), programme: nil)
    }

    private let espn = NetworkRef(key: "espn", displayName: "ESPN")

    // MARK: Matching

    @Test func unchangedRematchDoesNotInvalidateCards() async {
        let (store, _) = makeStore()
        let content = content()
        let id = games[0].id
        await store.update(games: games, contentRevision: 1, loadContent: { content })
        let idle = CallCounter()
        withObservationTracking {
            _ = store.isPending(gameID: id, currentContentRevision: 1)
            _ = store.matches(for: id)
        } onChange: { MainActor.assumeIsolated { idle.bump() } }
        await store.update(games: games, contentRevision: 1, loadContent: { content })
        #expect(idle.value == 0)

        await store.update(games: games, contentRevision: 2, loadContent: { content })
        #expect(idle.value == 1)
    }

    @Test func unchangedRematchDoesNotReplaceResults() async {
        let (store, _) = makeStore()
        let content = content()
        await store.update(games: games, contentRevision: 1, loadContent: { content })
        let flag = CallCounter()
        withObservationTracking { _ = store.results } onChange: { MainActor.assumeIsolated { flag.bump() } }
        await store.update(games: games, contentRevision: 1, loadContent: { content })
        #expect(flag.value == 0)

        let changed = CallCounter()
        withObservationTracking { _ = store.results } onChange: { MainActor.assumeIsolated { changed.bump() } }
        await store.update(games: Array(games.dropFirst()), contentRevision: 1, loadContent: { content })
        #expect(changed.value == 1)
    }

    @Test func updateProducesResults() async {
        let (store, _) = makeStore()
        let content = content()
        await store.update(games: games, contentRevision: 1, loadContent: { content })
        #expect(Set(store.results.keys) == Set(games.map(\.id)))
        #expect(store.matchedContentRevision == 1)
        #expect(!store.isMatching)
        #expect(store.matches(for: games[0].id)?.gameID == games[0].id)
    }

    @Test func indexRebuiltOnlyWhenContentRevisionChanges() async {
        let (store, _) = makeStore()
        let content = content()
        let calls = CallCounter()
        await store.update(games: games, contentRevision: 1, loadContent: { calls.bump(); return content })
        await store.update(games: games, contentRevision: 1, loadContent: { calls.bump(); return content })
        #expect(calls.value == 1)
        await store.update(games: games, contentRevision: 2, loadContent: { calls.bump(); return content })
        #expect(calls.value == 2)
    }

    @Test func newerUpdateWins() async {
        let (store, _) = makeStore()
        let gate = Gate()
        let first = Array(games.prefix(3))
        let second = Array(games.suffix(2))
        let slow = Task {
            await store.update(games: first, contentRevision: 1, loadContent: { await gate.pass(); return [] })
        }
        while await gate.entered == 0 { await Task.yield() }
        await store.update(games: second, contentRevision: 2, loadContent: { [] })
        await gate.open()
        await slow.value
        #expect(Set(store.results.keys) == Set(second.map(\.id)))
        #expect(store.matchedContentRevision == 2)
        #expect(!store.isMatching)
    }

    @Test func concurrentSameRevisionBuildsOnce() async {
        let (store, _) = makeStore()
        let gate = Gate()
        let content = content()
        let calls = CallCounter()
        let first = Task {
            await store.update(games: games, contentRevision: 1, loadContent: { calls.bump(); await gate.pass(); return content })
        }
        while await gate.entered == 0 { await Task.yield() }
        let second = Task {
            await store.update(games: games, contentRevision: 1, loadContent: { calls.bump(); await gate.pass(); return content })
        }
        var spins = 0
        while store.buildWaiterCount < 2 && spins < 10_000 { await Task.yield(); spins += 1 }
        #expect(store.buildWaiterCount == 2)
        await gate.open()
        await first.value
        await second.value
        #expect(calls.value == 1)
        #expect(Set(store.results.keys) == Set(games.map(\.id)))
    }

    @Test func pendingUntilCurrentContentMatched() async {
        let (store, _) = makeStore()
        let id = games[0].id
        #expect(store.isPending(gameID: id, currentContentRevision: 1))
        await store.update(games: games, contentRevision: 1, loadContent: { [] })
        #expect(!store.isPending(gameID: id, currentContentRevision: 1))
        #expect(store.isPending(gameID: id, currentContentRevision: 2))
        await store.update(games: games, contentRevision: 2, loadContent: { [] })
        #expect(!store.isPending(gameID: id, currentContentRevision: 2))
    }

    // MARK: Overrides

    @Test func pinPersistsAndReloads() async {
        let (store, file) = makeStore()
        await store.load()
        store.pin(streamMatch("2"), to: espn)
        await store.waitForSaves()
        #expect(store.saveProblem == nil)

        let (reloaded, _) = makeStore(file: file)
        await reloaded.load()
        #expect(reloaded.overrides.pinnedChannel(networkKey: "espn", sourceID: sourceID) == ChannelID(sourceID: sourceID, key: "2"))
        reloaded.unpin(espn, sourceID: sourceID)
        await reloaded.waitForSaves()
        let (again, _) = makeStore(file: file)
        await again.load()
        #expect(again.overrides.pins.isEmpty)
    }

    @Test func wrongGamePersistsAndReloads() async {
        let (store, file) = makeStore()
        await store.load()
        store.markWrongGame(ChannelID(sourceID: sourceID, key: "1"), gameID: "g1")
        await store.waitForSaves()

        let (reloaded, _) = makeStore(file: file)
        await reloaded.load()
        #expect(reloaded.overrides.isExcluded(ChannelID(sourceID: sourceID, key: "1"), gameID: "g1"))
    }

    @Test func oldExclusionsPrunedOnLoad() async throws {
        let file = tempFile()
        var seeded = MatchOverrides()
        seeded.exclusions = [
            GameExclusion(gameID: "old", channelID: ChannelID(sourceID: sourceID, key: "1"), createdAt: now.addingTimeInterval(-8 * 86400)),
            GameExclusion(gameID: "new", channelID: ChannelID(sourceID: sourceID, key: "1"), createdAt: now.addingTimeInterval(-86400)),
        ]
        try await JSONFileStore<MatchOverrides>(fileURL: file).save(seeded)

        let (store, _) = makeStore(file: file)
        #expect(!store.hasLoadedOverrides)
        await store.load()
        #expect(store.hasLoadedOverrides)
        #expect(store.overrides.exclusions.map(\.gameID) == ["new"])
        await store.waitForSaves()
        let onDisk = try #require(try await JSONFileStore<MatchOverrides>(fileURL: file).load())
        #expect(onDisk.exclusions.map(\.gameID) == ["new"])
    }

    @Test func overridesRevisionIncrementsOnEachMutation() async {
        let (store, _) = makeStore()
        await store.load()
        #expect(store.overridesRevision == 0)
        store.pin(streamMatch("1"), to: espn)
        #expect(store.overridesRevision == 1)
        store.markWrongGame(ChannelID(sourceID: sourceID, key: "2"), gameID: "g")
        #expect(store.overridesRevision == 2)
        store.unpin(espn, sourceID: sourceID)
        #expect(store.overridesRevision == 3)
        await store.waitForSaves()
    }
}
