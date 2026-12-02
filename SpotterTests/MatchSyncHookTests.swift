import Foundation
import Matching
import Observation
import SpotterModels
import Storage
import Testing
@testable import Spotter

@MainActor
private final class Seen {
    var overrides: [MatchOverrides] = []
}

@MainActor
struct MatchSyncHookTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let sourceID = SourceID.new()
    private let espn = NetworkRef(key: "espn", displayName: "ESPN")

    private func makeStore() -> (MatchStore, URL) {
        let url = URL.temporaryDirectory.appending(path: "SpotterTests-\(UUID().uuidString)/overrides.json")
        let now = now
        return (MatchStore(store: JSONFileStore(fileURL: url), now: { now }), url)
    }

    private func channel(_ key: String) -> Channel {
        Channel(
            id: ChannelID(sourceID: sourceID, key: key), sourceID: sourceID, name: "ESPN \(key)",
            normalizedName: "espn \(key)", streamURL: URL(string: "http://stream.example.com/\(key).ts")!)
    }

    private func streamMatch(_ key: String) -> StreamMatch {
        StreamMatch(
            channel: channel(key), sourceName: "Home", sourceOrder: 0, kind: .broadcast, score: 100,
            network: espn, programme: nil)
    }

    @Test func userEditsFireOnLocalChangeOncePerAcceptedChange() async {
        let (store, _) = makeStore()
        let seen = Seen()
        store.onLocalChange = { seen.overrides.append($0) }

        store.pin(streamMatch("1"), to: espn)
        #expect(seen.overrides.count == 1)
        store.markWrongGame(channel("1").id, gameID: "g1")
        #expect(seen.overrides.count == 2)
        store.markWrongGame(channel("1").id, gameID: "g1")   // idempotent: nothing changed
        #expect(seen.overrides.count == 2)
        store.unpin(espn, sourceID: sourceID)
        #expect(seen.overrides.count == 3)
        #expect(seen.overrides.last == store.overrides)
        await store.waitForSaves()
    }

    @Test func applySyncedBumpsRevisionSavesAndDoesNotEcho() async throws {
        let (store, url) = makeStore()
        let seen = Seen()
        store.onLocalChange = { seen.overrides.append($0) }
        var incoming = MatchOverrides()
        incoming.pin(channel("2").id, sourceID: sourceID, networkKey: "espn")
        let before = store.overridesRevision

        store.applySynced(incoming)
        await store.waitForSaves()

        #expect(store.overrides == incoming)
        #expect(store.overridesRevision == before + 1)
        #expect(seen.overrides.isEmpty)
        #expect(try await JSONFileStore<MatchOverrides>(fileURL: url).load() == incoming)
    }

    @Test func equalApplySyncedPublishesAndSavesNothing() async {
        let (store, url) = makeStore()
        let changed = Seen()
        withObservationTracking {
            _ = store.overrides
            _ = store.overridesRevision
        } onChange: { MainActor.assumeIsolated { changed.overrides.append(MatchOverrides()) } }

        store.applySynced(store.overrides)
        await store.waitForSaves()

        #expect(changed.overrides.isEmpty)
        #expect(store.overridesRevision == 0)
        #expect(!FileManager.default.fileExists(atPath: url.path(percentEncoded: false)))
    }
}
