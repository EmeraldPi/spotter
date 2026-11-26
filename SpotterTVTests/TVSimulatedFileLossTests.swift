import Foundation
import SpotterModels
import Storage
import Testing
@testable import SpotterTV

/// SIMULATED file loss (Phase 7 finding 1, best-effort storage): a disposable directory, `InMemorySecretStore`, a TV-local stub
/// loader and no network. These tests delete files by hand to see what the production store does next; they are not
/// evidence about real storage pressure or an OS purge. Behavior is pinned as observed; no `SourcesStore` change is in scope.
@MainActor @Suite struct TVSimulatedFileLossTests {
    /// One disposable library location shared by every store a test builds.
    private struct Env {
        let dir = URL.temporaryDirectory.appending(path: "SpotterTV-FileLoss-\(UUID().uuidString)", directoryHint: .isDirectory)
        let secrets = InMemorySecretStore()
        let loading = TVStubSourceLoading()

        var sourcesFile: URL { dir.appending(path: "sources.json") }
        func channelsFile(_ id: SourceID) -> URL { cacheDir(id).appending(path: "channels.bin") }
        func cacheDir(_ id: SourceID) -> URL { dir.appending(path: id.rawValue.uuidString, directoryHint: .isDirectory) }

        /// A NEW store over the same directory and secret store: exactly what a relaunch builds.
        @MainActor func makeStore() -> SourcesStore {
            let root = dir
            let library = SourceLibrary(
                secrets: secrets, sourcesFile: sourcesFile,
                cacheRoot: { root.appending(path: $0.rawValue.uuidString, directoryHint: .isDirectory) })
            return SourcesStore(library: library, loading: loading)
        }
    }

    private static let m3u = SourceDraft(name: "Loss Playlist", kind: .m3u, m3uURL: "http://stub.example.invalid/list.m3u")

    private func channelNames(_ store: SourcesStore) async -> [String] {
        await store.matchContent().flatMap(\.channels).map(\.name)
    }

    /// Seeds one M3U source and returns it with the metadata and cache on disk verified.
    private func seedOneSource(_ env: Env) async throws -> SourceID {
        let store = env.makeStore()
        await store.start()
        let id = try await store.add(Self.m3u)
        await store.waitForRefresh(id)
        let status = try #require(store.statuses[id])
        #expect(status.channelsRefreshedAt != nil)
        #expect(status.channelCount == 1)
        #expect(FileManager.default.fileExists(atPath: env.sourcesFile.path))
        #expect(FileManager.default.fileExists(atPath: env.channelsFile(id).path))
        #expect(await channelNames(store) == [TVStubSourceLoading.channelName])
        return id
    }

    @Test func missingChannelCacheUnderFreshMetadataWaitsForRefreshNow() async throws {
        let env = Env()
        defer { try? FileManager.default.removeItem(at: env.dir) }
        let id = try await seedOneSource(env)
        let callsBefore = await env.loading.channelCalls

        try FileManager.default.removeItem(at: env.channelsFile(id))
        #expect(FileManager.default.fileExists(atPath: env.channelsFile(id).path) == false)

        let relaunched = env.makeStore()
        await relaunched.start()
        await relaunched.waitForRefresh(id)
        // Fresh `channelsRefreshedAt` suppresses the reload: no channel load, and the channels are simply gone.
        #expect(await env.loading.channelCalls == callsBefore)
        #expect(await channelNames(relaunched).isEmpty)
        // The status still reads its old count (the owner decision: a manual Refresh Now may be needed).
        #expect(relaunched.statuses[id]?.channelCount == 1)
        #expect(relaunched.libraryProblem == nil)
    }

    @Test func missingChannelCacheIsRestoredByRefreshNow() async throws {
        let env = Env()
        defer { try? FileManager.default.removeItem(at: env.dir) }
        let id = try await seedOneSource(env)
        try FileManager.default.removeItem(at: env.channelsFile(id))

        let relaunched = env.makeStore()
        await relaunched.start()
        await relaunched.waitForRefresh(id)
        #expect(await channelNames(relaunched).isEmpty)
        let callsBefore = await env.loading.channelCalls

        await relaunched.refresh(id, force: true)
        #expect(await env.loading.channelCalls == callsBefore + 1)
        #expect(await channelNames(relaunched) == [TVStubSourceLoading.channelName])
        #expect(FileManager.default.fileExists(atPath: env.channelsFile(id).path))
    }

    @Test func missingIndexWithSecretsPresentReadsEmptyAndReAddWorks() async throws {
        let env = Env()
        defer { try? FileManager.default.removeItem(at: env.dir) }
        let seeding = env.makeStore()
        await seeding.start()
        let xtream = SourceDraft(
            name: "Loss Xtream", kind: .xtream, xtreamServer: "stub.example.invalid:8080", xtreamUsername: "user",
            xtreamPassword: "fake-password-1234")
        let oldID = try await seeding.add(xtream)
        await seeding.waitForRefresh(oldID)
        #expect(try await env.secrets.sourceSecrets(oldID) != nil)

        try FileManager.default.removeItem(at: env.sourcesFile)

        let relaunched = env.makeStore()
        await relaunched.start()
        #expect(relaunched.hasLoaded)
        #expect(relaunched.sources.isEmpty)
        #expect(relaunched.libraryProblem == nil)

        let newID = try await relaunched.add(Self.m3u)
        await relaunched.waitForRefresh(newID)
        #expect(newID != oldID)
        #expect(relaunched.sources.count == 1)
        // Only the known seeded account can be counted (the secret store has no enumeration): the old source's
        // secrets are orphaned, not cleaned up.
        let orphaned = try await env.secrets.sourceSecrets(oldID) != nil ? 1 : 0
        #expect(orphaned == 1)
    }
}
