import Foundation
import SpotterModels
import Testing
@testable import Storage

@Suite struct SourceLibraryTests {
    struct Env {
        let root: URL
        let secrets = InMemorySecretStore()
        let library: SourceLibrary
        let cacheRoot: URL

        init() {
            root = FileManager.default.temporaryDirectory.appending(path: "srclib-\(UUID().uuidString)")
            let cacheBase = root.appending(path: "caches")
            cacheRoot = cacheBase
            library = SourceLibrary(
                secrets: secrets,
                sourcesFile: root.appending(path: "support/sources.json"),
                cacheRoot: { cacheBase.appending(path: $0.rawValue.uuidString) })
        }

        func directory(_ id: SourceID) -> URL { cacheRoot.appending(path: id.rawValue.uuidString) }
        func cleanup() { try? FileManager.default.removeItem(at: root) }
    }

    private func xtream(_ id: SourceID = .new()) -> Source {
        Source(id: id, name: "Xt", kind: .xtream, xtreamServer: URL(string: "http://host:8080"),
               xtreamUsername: "u", addedAt: Date(timeIntervalSince1970: 1_700_000_000))
    }

    private func m3u(_ id: SourceID = .new()) -> Source {
        Source(id: id, name: "M3U", kind: .m3u, hasGuideOverride: true, isEnabled: false,
               addedAt: Date(timeIntervalSince1970: 1_700_000_100))
    }

    private func channel(_ id: SourceID, _ key: String, url: String) -> Channel {
        Channel(id: ChannelID(sourceID: id, key: key), sourceID: id, name: "ESPN \(key)",
                normalizedName: "espn", streamURL: URL(string: url)!)
    }

    @Test func sourcesAndStatusesRoundTrip() async throws {
        let env = Env()
        defer { env.cleanup() }
        #expect(try await env.library.load().sources.isEmpty)
        let a = xtream(), b = m3u()
        let statuses: [SourceID: SourceStatus] = [
            a.id: SourceStatus(channelCount: 5, channelsRefreshedAt: Date(timeIntervalSince1970: 1_700_000_000.5),
                               channelsProblem: .unreachable),
            b.id: .empty,
        ]
        try await env.library.save(sources: [b, a], statuses: statuses)
        let loaded = try await env.library.load()
        #expect(loaded.sources == [b, a])
        #expect(loaded.statuses == statuses)
    }

    private actor MemorySourcesStore: SourcesFileStoring {
        var data: Data?
        func loadData() async throws -> Data? { data }
        func saveData(_ data: Data) async throws { self.data = data }
    }

    @Test func libraryRoundTripsThroughCustomStore() async throws {
        let store = MemorySourcesStore()
        let root = FileManager.default.temporaryDirectory.appending(path: "srclib-\(UUID().uuidString)")
        let library = SourceLibrary(
            secrets: InMemorySecretStore(), sourcesFileStore: store, quarantineURL: nil,
            cacheRoot: { root.appending(path: $0.rawValue.uuidString) })
        #expect(try await library.load().sources.isEmpty)
        let a = xtream(), b = m3u()
        let statuses: [SourceID: SourceStatus] = [
            a.id: SourceStatus(channelCount: 5, channelsRefreshedAt: Date(timeIntervalSince1970: 1_700_000_000.5)),
            b.id: .empty,
        ]
        try await library.save(sources: [b, a], statuses: statuses, pendingDeletions: [])
        #expect(await store.data != nil)
        let loaded = try await library.load()
        #expect(loaded.sources == [b, a])
        #expect(loaded.statuses == statuses)
        await #expect(throws: SourceProblem.storage) { try await library.quarantineSourcesFile() }
    }

    @Test func fileStoreReadsFilesWrittenByJSONFileStore() async throws {
        let env = Env()
        defer { env.cleanup() }
        let file = env.root.appending(path: "support/sources.json")
        let a = xtream()
        // Same bytes the pre-seam library wrote: JSONFileStore's ISO8601 millisecond dates.
        struct Legacy: Codable, Sendable {
            struct Entry: Codable, Sendable { var id: SourceID; var status: SourceStatus }
            var sources: [Source]; var statuses: [Entry]; var pendingDeletions: [SourceID]
        }
        try await JSONFileStore<Legacy>(fileURL: file).save(
            Legacy(sources: [a], statuses: [.init(id: a.id, status: .empty)], pendingDeletions: []))
        let loaded = try await env.library.load()
        #expect(loaded.sources == [a])
    }

    @Test func pendingDeletionsRoundTripAndOldFilesDecodeAsEmpty() async throws {
        let env = Env()
        defer { env.cleanup() }
        let a = xtream(), gone = SourceID.new()
        try await env.library.save(sources: [a], statuses: [a.id: .empty], pendingDeletions: [gone])
        #expect(try await env.library.load().pendingDeletions == [gone])
        try await env.library.save(sources: [a], statuses: [a.id: .empty])
        #expect(try await env.library.load().pendingDeletions.isEmpty)

        // A file written before the field existed.
        let url = env.root.appending(path: "support/sources.json")
        var object = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        object["pendingDeletions"] = nil
        try JSONSerialization.data(withJSONObject: object).write(to: url)
        let loaded = try await env.library.load()
        #expect(loaded.sources == [a])
        #expect(loaded.pendingDeletions.isEmpty)
    }

    @Test func secretsRoundTrip() async throws {
        let env = Env()
        defer { env.cleanup() }
        let id = SourceID.new()
        #expect(try await env.library.secrets(for: id) == nil)
        let secrets = SourceSecrets(xtreamPassword: "pw", m3uURL: URL(string: "http://h/p.m3u"))
        try await env.library.setSecrets(secrets, for: id)
        #expect(try await env.library.secrets(for: id) == secrets)
        try await env.library.setSecrets(nil, for: id)
        #expect(try await env.library.secrets(for: id) == nil)
    }

    @Test func channelsAndDiscoveredURLsRoundTripEncrypted() async throws {
        let env = Env()
        defer { env.cleanup() }
        let id = SourceID.new()
        #expect(try await env.library.cache(for: id) == nil)
        let channels = [channel(id, "1", url: "http://h/live/u/p/1.ts")]
        let guideURL = URL(string: "http://h/xmltv.php?username=u&password=p")!
        try await env.library.saveChannels(channels, discoveredGuideURLs: [guideURL], for: id)
        let cache = try #require(try await env.library.cache(for: id))
        #expect(cache.channels == channels)
        #expect(cache.discoveredGuideURLs == [guideURL])
        #expect(cache.guideChannels.isEmpty && cache.programmes.isEmpty)
        let raw = try Data(contentsOf: env.directory(id).appending(path: "channels.bin"))
        #expect(raw.range(of: Data("live/u/p".utf8)) == nil)
    }

    @Test func guideRoundTripKeepsChannels() async throws {
        let env = Env()
        defer { env.cleanup() }
        let id = SourceID.new()
        let channels = [channel(id, "1", url: "http://h/1.ts")]
        try await env.library.saveChannels(channels, discoveredGuideURLs: [], for: id)
        let guide = [GuideChannel(id: "espn.us", displayNames: ["ESPN"])]
        let programmes = [Programme(guideChannelID: "espn.us", start: Date(timeIntervalSince1970: 1_700_000_000),
                                    stop: Date(timeIntervalSince1970: 1_700_003_600), title: "Game")]
        try await env.library.saveGuide(channels: guide, programmes: programmes, for: id)
        let cache = try #require(try await env.library.cache(for: id))
        #expect(cache.channels == channels)
        #expect(cache.guideChannels == guide)
        #expect(cache.programmes == programmes)
    }

    @Test func guideOnlyCacheIsReturned() async throws {
        let env = Env()
        defer { env.cleanup() }
        let id = SourceID.new()
        try await env.library.saveGuide(channels: [GuideChannel(id: "a", displayNames: ["A"])], programmes: [], for: id)
        let cache = try #require(try await env.library.cache(for: id))
        #expect(cache.channels.isEmpty)
        #expect(cache.guideChannels.count == 1)
    }

    @Test func unreadableChannelsFileIsDeletedAndTreatedAsMissing() async throws {
        let env = Env()
        defer { env.cleanup() }
        let id = SourceID.new()
        try await env.library.saveChannels([channel(id, "1", url: "http://h/1.ts")], discoveredGuideURLs: [], for: id)
        try await env.library.saveGuide(channels: [GuideChannel(id: "a", displayNames: ["A"])], programmes: [], for: id)
        let file = env.directory(id).appending(path: "channels.bin")
        try Data("garbage".utf8).write(to: file)
        let cache = try #require(try await env.library.cache(for: id))
        #expect(cache.channels.isEmpty)
        #expect(cache.guideChannels.count == 1)
        #expect(!FileManager.default.fileExists(atPath: file.path))
    }

    @Test func unreadableEverythingReturnsNil() async throws {
        let env = Env()
        defer { env.cleanup() }
        let id = SourceID.new()
        try await env.library.saveChannels([channel(id, "1", url: "http://h/1.ts")], discoveredGuideURLs: [], for: id)
        try Data("garbage".utf8).write(to: env.directory(id).appending(path: "channels.bin"))
        #expect(try await env.library.cache(for: id) == nil)
    }

    @Test func guideIconURLsAreEncryptedAtRest() async throws {
        let env = Env()
        defer { env.cleanup() }
        let id = SourceID.new()
        let icon = URL(string: "http://host/icons/a.png?token=S3cretTok")!
        let guide = [GuideChannel(id: "a", displayNames: ["A"], iconURL: icon)]
        try await env.library.saveGuide(channels: guide, programmes: [], for: id)
        let (scanned, leaks) = try Self.scan(env.root, for: "S3cretTok")
        #expect(scanned >= 1)
        #expect(leaks.isEmpty, "secret found in \(leaks)")
        let cache = try #require(try await env.library.cache(for: id))
        #expect(cache.guideChannels == guide)
    }

    @Test func legacyPlaintextGuideIsDeletedAndTreatedAsMissing() async throws {
        let env = Env()
        defer { env.cleanup() }
        let id = SourceID.new()
        let channels = [channel(id, "1", url: "http://h/1.ts")]
        try await env.library.saveChannels(channels, discoveredGuideURLs: [], for: id)
        let legacy = env.directory(id).appending(path: "guide.json")
        try Data(#"{"guideChannels":[{"id":"a","displayNames":["A"],"iconURL":"http://h/i.png?token=S3cretTok"}],"programmes":[]}"#.utf8)
            .write(to: legacy)
        let cache = try #require(try await env.library.cache(for: id))
        #expect(cache.channels == channels)
        #expect(cache.guideChannels.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: legacy.path))
        #expect(try Self.scan(env.root, for: "S3cretTok").leaks.isEmpty)
    }

    @Test func corruptGuideFileIsDeletedAndTreatedAsMissing() async throws {
        let env = Env()
        defer { env.cleanup() }
        let id = SourceID.new()
        let channels = [channel(id, "1", url: "http://h/1.ts")]
        try await env.library.saveChannels(channels, discoveredGuideURLs: [], for: id)
        let file = env.directory(id).appending(path: "guide.bin")
        try Data("{not json".utf8).write(to: file)
        let cache = try #require(try await env.library.cache(for: id))
        #expect(cache.channels == channels)
        #expect(cache.guideChannels.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: file.path))
    }

    @Test func deleteRemovesSecretsAndDirectoryAndIsIdempotent() async throws {
        let env = Env()
        defer { env.cleanup() }
        let id = SourceID.new()
        try await env.library.setSecrets(SourceSecrets(xtreamPassword: "pw"), for: id)
        try await env.library.saveChannels([channel(id, "1", url: "http://h/1.ts")], discoveredGuideURLs: [], for: id)
        try await env.library.delete(id)
        #expect(try await env.library.secrets(for: id) == nil)
        #expect(!FileManager.default.fileExists(atPath: env.directory(id).path))
        #expect(try await env.library.cache(for: id) == nil)
        try await env.library.delete(id)
    }

    @Test func deleteAttemptsCacheRemovalWhenSecretRemovalFails() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "srclib-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let id = SourceID.new()
        let dir = root.appending(path: "caches/\(id.rawValue.uuidString)")
        let library = SourceLibrary(
            secrets: FailingDeleteSecretStore(), sourcesFile: root.appending(path: "sources.json"),
            cacheRoot: { _ in dir })
        try await library.saveChannels([channel(id, "1", url: "http://h/1.ts")], discoveredGuideURLs: [], for: id)
        #expect(FileManager.default.fileExists(atPath: dir.path))
        await #expect(throws: FailingDeleteSecretStore.Failure.self) { try await library.delete(id) }
        #expect(!FileManager.default.fileExists(atPath: dir.path))
    }

    private struct FailingDeleteSecretStore: SecretStore {
        struct Failure: Error {}
        let base = InMemorySecretStore()
        func data(for account: String) async throws -> Data? { try await base.data(for: account) }
        func setData(_ data: Data?, for account: String) async throws {
            if data == nil { throw Failure() }
            try await base.setData(data, for: account)
        }
        func storeIfAbsent(_ data: Data, for account: String) async throws -> Data {
            try await base.storeIfAbsent(data, for: account)
        }
    }

    @Test func noSecretReachesPlainFiles() async throws {
        let env = Env()
        defer { env.cleanup() }
        let x = xtream(), m = m3u()
        try await env.library.setSecrets(SourceSecrets(xtreamPassword: "S3cretPW"), for: x.id)
        try await env.library.setSecrets(
            SourceSecrets(m3uURL: URL(string: "http://host/get.php?username=u&password=S3cretPW")), for: m.id)
        try await env.library.save(sources: [x, m], statuses: [x.id: .empty, m.id: .empty])
        for id in [x.id, m.id] {
            try await env.library.saveChannels(
                [channel(id, "1", url: "http://host/live/u/S3cretPW/1.ts")],
                discoveredGuideURLs: [URL(string: "http://host/xmltv.php?password=S3cretPW")!], for: id)
            try await env.library.saveGuide(channels: [GuideChannel(id: "a", displayNames: ["A"])], programmes: [], for: id)
        }
        let (scanned, leaks) = try Self.scan(env.root, for: "S3cretPW")
        #expect(leaks.isEmpty, "secret found in \(leaks)")
        #expect(scanned >= 5)
    }

    @Test func saveAfterDeleteIsNoOp() async throws {
        let env = Env()
        defer { env.cleanup() }
        let id = SourceID.new()
        try await env.library.saveChannels([channel(id, "1", url: "http://h/1.ts")], discoveredGuideURLs: [], for: id)
        try await env.library.delete(id)
        try await env.library.saveChannels([channel(id, "1", url: "http://h/1.ts")], discoveredGuideURLs: [], for: id)
        try await env.library.saveGuide(channels: [GuideChannel(id: "a", displayNames: ["A"])], programmes: [], for: id)
        try await env.library.setSecrets(SourceSecrets(xtreamPassword: "pw"), for: id)
        #expect(!FileManager.default.fileExists(atPath: env.directory(id).path))
        #expect(try await env.library.secrets(for: id) == nil)
    }

    @Test func concurrentSaveAndDeleteLeavesNothing() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "srclib-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let gate = Gate()
        let store = GatedSecretStore(gate: gate)
        let id = SourceID.new()
        let dir = root.appending(path: "caches/\(id.rawValue.uuidString)")
        let library = SourceLibrary(
            secrets: store, sourcesFile: root.appending(path: "sources.json"), cacheRoot: { _ in dir })
        let save = Task {
            try await library.saveChannels([channel(id, "1", url: "http://h/1.ts")], discoveredGuideURLs: [], for: id)
        }
        while !(await gate.isWaiting) { await Task.yield() }  // save is provably suspended mid-flight
        let delete = Task { try await library.delete(id) }
        var spins = 0
        while await library.queuedOperationCount(for: id) < 2 {  // delete has reached the library
            spins += 1
            try #require(spins < 100_000, "delete never reached the library")
            await Task.yield()
        }
        await gate.release()
        try await save.value
        try await delete.value
        #expect(!FileManager.default.fileExists(atPath: dir.path))
        #expect(try await library.secrets(for: id) == nil)
    }

    @Test func finishedOperationsArePruned() async throws {
        let env = Env()
        defer { env.cleanup() }
        let id = SourceID.new()
        try await env.library.saveChannels([channel(id, "1", url: "http://h/1.ts")], discoveredGuideURLs: [], for: id)
        _ = try await env.library.cache(for: id)
        try await env.library.delete(id)
        #expect(await env.library.queuedOperationCount(for: id) == 0)
    }

    private actor Gate {
        private var continuation: CheckedContinuation<Void, Never>?
        private var released = false
        private(set) var isWaiting = false
        func wait() async {
            if released { return }
            isWaiting = true
            await withCheckedContinuation { continuation = $0 }
        }
        func release() {
            released = true
            continuation?.resume()
            continuation = nil
        }
    }

    /// Suspends the cache-key lookup until the gate is released.
    private struct GatedSecretStore: SecretStore {
        let gate: Gate
        let base = InMemorySecretStore()
        func data(for account: String) async throws -> Data? {
            if account == "cache-key" { await gate.wait() }
            return try await base.data(for: account)
        }
        func setData(_ data: Data?, for account: String) async throws { try await base.setData(data, for: account) }
        func storeIfAbsent(_ data: Data, for account: String) async throws -> Data {
            try await base.storeIfAbsent(data, for: account)
        }
    }

    private static func scan(_ root: URL, for secret: String) throws -> (scanned: Int, leaks: [String]) {
        let needle = Data(secret.utf8)
        var scanned = 0
        var leaks: [String] = []
        let files = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.isRegularFileKey])
        while let url = files?.nextObject() as? URL {
            guard try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else { continue }
            scanned += 1
            if try Data(contentsOf: url).range(of: needle) != nil { leaks.append(url.lastPathComponent) }
        }
        return (scanned, leaks)
    }

    @Test func quarantineMovesUnreadableSourcesFileAndReplacesOlderCopy() async throws {
        let env = Env()
        defer { env.cleanup() }
        let directory = env.root.appending(path: "support")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = directory.appending(path: "sources.json")
        let copy = directory.appending(path: "sources.unreadable.json")
        try Data("old copy".utf8).write(to: copy)
        let garbage = Data("{ not json".utf8)
        try garbage.write(to: file)

        await #expect(throws: (any Error).self) { try await env.library.load() }
        try await env.library.quarantineSourcesFile()

        #expect(!FileManager.default.fileExists(atPath: file.path(percentEncoded: false)))
        #expect(try Data(contentsOf: copy) == garbage)
        #expect(try await env.library.load().sources.isEmpty)
        try await env.library.quarantineSourcesFile()   // nothing to move: no-op
        #expect(try Data(contentsOf: copy) == garbage)
    }
}
