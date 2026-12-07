import CloudSync
import Foundation
import SpotterModels
import Storage
import Testing
@testable import SpotterTV

/// The tvOS Caches purge: `sources.json` and `sync.json` vanish while the Keychain stays (or vanishes too), and
/// the cloud copy restores everything. There is no special restore path: it is the general union with an empty
/// local list and no deletion effect.
@MainActor
struct TVSyncPurgeRestoreTests {
    /// One simulated device over a temp "Caches" directory (TV-local; the iOS harness is not shared).
    @MainActor
    final class Device {
        let root: URL
        let cloud: InMemoryCloud
        let secretsCloud: InMemorySecretsCloud
        let secrets: InMemorySecretStore
        let flag: InMemorySyncEnabledFlag
        let transport: InMemorySecretsTransport
        let library: SourceLibrary
        let loading = TVStubSourceLoading()
        let preferences: PreferencesStore
        let matches: MatchStore
        let sources: SourcesStore
        let coordinator: SyncCoordinator

        init(
            cloud: InMemoryCloud, secretsCloud: InMemorySecretsCloud, root: URL? = nil,
            secrets: InMemorySecretStore = InMemorySecretStore(), flag: InMemorySyncEnabledFlag = InMemorySyncEnabledFlag()
        ) {
            let root = root ?? URL.temporaryDirectory.appending(path: "SpotterTVSync-\(UUID().uuidString)", directoryHint: .isDirectory)
            self.root = root
            self.cloud = cloud
            self.secretsCloud = secretsCloud
            self.secrets = secrets
            self.flag = flag
            let kvs = cloud.device(startsWithInitialSync: true)
            transport = InMemorySecretsTransport(cloud: secretsCloud)
            let cacheRoot: @Sendable (SourceID) -> URL = { id in root.appending(path: id.rawValue.uuidString, directoryHint: .isDirectory) }
            library = SourceLibrary(secrets: secrets, sourcesFile: root.appending(path: "sources.json"), cacheRoot: cacheRoot)
            preferences = PreferencesStore(store: JSONFileStore(fileURL: root.appending(path: "preferences.json")))
            matches = MatchStore(store: JSONFileStore(fileURL: root.appending(path: "overrides.json")))
            sources = SourcesStore(library: library, loading: loading)
            let state = SyncLocalStateStore(fileURL: root.appending(path: "sync.json"), flag: flag)
            let engine = SyncEngine(store: kvs, account: InMemoryAccountProbe(.available(fingerprint: Data([9]))), state: state)
            let library = library
            coordinator = SyncCoordinator(
                engine: engine, store: kvs, stateStore: state, transport: transport, secretStore: secrets,
                loadSecrets: { try await library.secrets(for: $0) },
                secretStateFile: root.appending(path: "sync-secrets.json"),
                preferences: preferences, sources: sources, matches: matches, synthesizesInitialSync: false)
        }

        /// The app's startup order, then the cloud's own initial sync (every fake device gets one on its first
        /// delivery, empty or not).
        func launch() async {
            await preferences.load()
            await matches.load()
            // The apps' wiring: the sources store starts concurrently with sync, expecting the coordinator's credential gate.
            sources.expectCredentialGate()
            async let started: Void = sources.start()
            await coordinator.start()
            sources.stopExpectingCredentialGate()
            await started
            cloud.deliverPending()
            for _ in 0..<60 { await Task.yield() }
            await coordinator.waitForRefreshes()
        }

        /// A purge: the OS drops Caches files; the Keychain is a separate store.
        func purgeFiles(includingSecretState: Bool) async throws {
            coordinator.stop()
            // Quiesce the old process before its files go: stopping only cancels, and a still-running pass, refresh or save
            // would otherwise rewrite (or race the removal of) the very files this purge deletes.
            await coordinator.waitForRefreshes()
            for source in sources.sources { await sources.waitForRefresh(source.id) }
            for _ in 0..<200 { await Task.yield() }
            for name in ["sources.json", "sync.json"] + (includingSecretState ? ["sync-secrets.json"] : []) {
                try? FileManager.default.removeItem(at: root.appending(path: name))
            }
        }

        func relaunched(keepingKeychain: Bool) -> Device {
            Device(
                cloud: cloud, secretsCloud: secretsCloud, root: root,
                secrets: keepingKeychain ? secrets : InMemorySecretStore(), flag: flag)
        }
    }

    private func eventually(_ condition: @MainActor () async -> Bool) async -> Bool {
        for _ in 0..<600 {
            if await condition() { return true }
            try? await Task.sleep(for: .milliseconds(5))
        }
        return false
    }

    /// A phone-side library that already published one Xtream source, so the cloud holds a list and secrets.
    private func seededCloud() async throws -> (cloud: InMemoryCloud, secretsCloud: InMemorySecretsCloud, id: SourceID, phone: Device) {
        let cloud = InMemoryCloud()
        let secretsCloud = InMemorySecretsCloud()
        let phone = Device(cloud: cloud, secretsCloud: secretsCloud)
        await phone.launch()
        let draft = SourceDraft(
            name: "Panel", kind: .xtream, xtreamServer: "example.com:8080", xtreamUsername: "user", xtreamPassword: "pw-secret-1")
        let id = try await phone.sources.add(draft)
        await phone.sources.waitForRefresh(id)
        await phone.coordinator.waitForRefreshes()
        await phone.coordinator.handleScenePhase(.background)
        await phone.coordinator.waitForRefreshes()
        return (cloud, secretsCloud, id, phone)
    }

    @Test func aTotalPurgeRestoresTheListAndTheSecretsFromTheCloudWithNoDeletion() async throws {
        let (cloud, secretsCloud, id, phone) = try await seededCloud()
        let tv = Device(cloud: cloud, secretsCloud: secretsCloud)
        await tv.launch()
        cloud.deliverPending()
        #expect(await eventually { tv.sources.sources.map(\.id) == [id] })
        #expect(await eventually { (try? await tv.library.secrets(for: id))?.xtreamPassword == "pw-secret-1" })

        // The purge: files gone AND the Keychain empty (the worst case). A relaunch builds fresh stores.
        try await tv.purgeFiles(includingSecretState: true)
        let relaunched = tv.relaunched(keepingKeychain: false)
        await relaunched.launch()
        #expect(relaunched.sources.loadOrigin == .missing)
        #expect(relaunched.coordinator.restoredFromCloud)
        cloud.deliverPending()
        #expect(await eventually { relaunched.sources.sources.map(\.id) == [id] })
        #expect(await eventually { (try? await relaunched.library.secrets(for: id))?.xtreamPassword == "pw-secret-1" })
        // The forced load for the restored source ran once the credentials were in place.
        #expect(await eventually { await relaunched.loading.channelCalls >= 1 })
        #expect(await relaunched.coordinator.service.mayRequest(sourceID: id))
        #expect(relaunched.sources.sources.first?.xtreamUsername == "user")

        // Nothing was read as a deletion: the phone still has the source, with its credentials.
        await relaunched.coordinator.handleScenePhase(.background)
        cloud.deliverPending()
        for _ in 0..<80 { await Task.yield() }
        #expect(phone.sources.sources.map(\.id) == [id])
        #expect((try? await phone.library.secrets(for: id))?.xtreamPassword == "pw-secret-1")
        #expect(try await phone.transport.fetch(id)?.isDeleted == false)
    }

    @Test func aFilesOnlyPurgeKeepsTheKeychainAndStillRestoresTheList() async throws {
        let (cloud, secretsCloud, id, _) = try await seededCloud()
        let tv = Device(cloud: cloud, secretsCloud: secretsCloud)
        await tv.launch()
        cloud.deliverPending()
        #expect(await eventually { (try? await tv.library.secrets(for: id))?.xtreamPassword == "pw-secret-1" })

        try await tv.purgeFiles(includingSecretState: false)
        let relaunched = tv.relaunched(keepingKeychain: true)
        await relaunched.launch()
        cloud.deliverPending()
        #expect(await eventually { relaunched.sources.sources.map(\.id) == [id] })
        #expect(await eventually { await relaunched.loading.channelCalls >= 1 })
        #expect((try? await relaunched.library.secrets(for: id))?.xtreamPassword == "pw-secret-1")
        #expect(relaunched.coordinator.awaitingCredentials.isEmpty)
    }

    @Test func aPurgeWithSyncOffStaysOffAndTouchesNothing() async throws {
        let (cloud, secretsCloud, id, _) = try await seededCloud()
        let tv = Device(cloud: cloud, secretsCloud: secretsCloud)
        await tv.launch()
        await tv.coordinator.setEnabled(false)
        #expect(await tv.flag.value == false)

        try await tv.purgeFiles(includingSecretState: true)
        let relaunched = tv.relaunched(keepingKeychain: true)
        await relaunched.launch()
        // The consent flag lives in the Keychain, so the purge cannot turn sync back on.
        #expect(!relaunched.coordinator.isEnabled)
        #expect(relaunched.coordinator.availability == .disabled)
        cloud.deliverPending()
        for _ in 0..<80 { await Task.yield() }
        #expect(relaunched.sources.sources.isEmpty)
        #expect(relaunched.transport.totalCalls == 0)
        _ = id
    }
}
