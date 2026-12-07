import CloudSync
import Foundation
import SpotterModels
import Storage
@testable import Spotter

/// Counts non-removal writes per key and forwards everything else to a real in-memory device.
@MainActor
final class CountingKeyValueStore: KeyValueSyncStoring {
    let base: InMemoryKeyValueSyncStore
    private(set) var writes: [String: Int] = [:]

    init(_ base: InMemoryKeyValueSyncStore) { self.base = base }

    var totalWrites: Int { writes.values.reduce(0, +) }
    func writes(for key: String) -> Int { writes[key, default: 0] }

    func data(forKey key: String) -> Data? { base.data(forKey: key) }
    func set(_ data: Data?, forKey key: String) {
        if data != nil { writes[key, default: 0] += 1 }
        base.set(data, forKey: key)
    }
    @discardableResult func synchronize() -> Bool { base.synchronize() }
    var rejectedKeys: Set<String> { base.rejectedKeys }
    var changes: AsyncStream<KeyValueSyncChange> { base.changes }
    var lastRawNotification: KVSNotificationRecord? { base.lastRawNotification }
}

/// Holds the coordinator's debounce timer until the test fires it.
actor ManualSleeper {
    private var waiters: [UUID: CheckedContinuation<Void, any Error>] = [:]
    private(set) var requests = 0

    var pending: Int { waiters.count }

    func sleep(_ duration: Duration) async throws {
        requests += 1
        let id = UUID()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { waiters[id] = $0 }
        } onCancel: {
            Task { await self.cancel(id) }
        }
    }

    private func cancel(_ id: UUID) {
        waiters.removeValue(forKey: id)?.resume(throwing: CancellationError())
    }

    func fire() {
        let all = waiters
        waiters = [:]
        for waiter in all.values { waiter.resume() }
    }
}

/// Records every Keychain policy the coordinator applies.
actor PolicySpy {
    private(set) var calls: [KeychainSyncPolicy] = []
    func record(_ policy: KeychainSyncPolicy) { calls.append(policy) }
}

/// One simulated device: real stores on a temp directory, an in-memory Keychain, the shared in-memory clouds.
@MainActor
final class SyncTestDevice {
    let root: URL
    let cloud: InMemoryCloud
    let secretsCloud: InMemorySecretsCloud
    let secrets: InMemorySecretStore
    let flag: InMemorySyncEnabledFlag
    let probe: InMemoryAccountProbe
    let kvs: CountingKeyValueStore
    let transport: InMemorySecretsTransport
    let library: SourceLibrary
    let loading: StubSourceLoading
    let preferences: PreferencesStore
    let matches: MatchStore
    let sources: SourcesStore
    let sleeper = ManualSleeper()
    /// The contact wake's own sleeper: `fire()` plays the elapsed bounded wait (`requests` counts armed wakes).
    let contactSleeper = ManualSleeper()
    let policy = PolicySpy()
    let coordinator: SyncCoordinator

    init(
        cloud: InMemoryCloud, secretsCloud: InMemorySecretsCloud, root: URL? = nil,
        secrets: InMemorySecretStore = InMemorySecretStore(), flag: InMemorySyncEnabledFlag = InMemorySyncEnabledFlag(),
        fileStore: (any SourcesFileStoring)? = nil, synthesizesInitialSync: Bool = true,
        cloudInitialSync: Bool = false, prefilledSilently: Bool = false, loading: StubSourceLoading = StubSourceLoading(),
        sourcesNow: @escaping () -> Date = Date.init
    ) {
        let root = root ?? URL.temporaryDirectory.appending(path: "SpotterSync-\(UUID().uuidString)", directoryHint: .isDirectory)
        self.root = root
        self.cloud = cloud
        self.secretsCloud = secretsCloud
        self.secrets = secrets
        self.flag = flag
        self.loading = loading
        probe = InMemoryAccountProbe(.available(fingerprint: Data([1, 2, 3])))
        kvs = CountingKeyValueStore(
            prefilledSilently ? cloud.silentlyPrefilledDevice() : cloud.device(startsWithInitialSync: cloudInitialSync))
        transport = InMemorySecretsTransport(cloud: secretsCloud)
        let cacheRoot: @Sendable (SourceID) -> URL = { id in
            root.appending(path: id.rawValue.uuidString, directoryHint: .isDirectory)
        }
        if let fileStore {
            library = SourceLibrary(secrets: secrets, sourcesFileStore: fileStore, quarantineURL: nil, cacheRoot: cacheRoot)
        } else {
            library = SourceLibrary(secrets: secrets, sourcesFile: root.appending(path: "sources.json"), cacheRoot: cacheRoot)
        }
        preferences = PreferencesStore(store: JSONFileStore(fileURL: root.appending(path: "preferences.json")))
        matches = MatchStore(store: JSONFileStore(fileURL: root.appending(path: "overrides.json")))
        sources = SourcesStore(library: library, loading: loading, now: sourcesNow)
        let state = SyncLocalStateStore(fileURL: root.appending(path: "sync.json"), flag: flag)
        let engine = SyncEngine(store: kvs, account: probe, state: state)
        let sleeper = sleeper
        let contactSleeper = contactSleeper
        let policy = policy
        let library = library
        coordinator = SyncCoordinator(
            engine: engine, store: kvs, stateStore: state, transport: transport, secretStore: secrets,
            loadSecrets: { try await library.secrets(for: $0) },
            secretStateFile: root.appending(path: "sync-secrets.json"),
            preferences: preferences, sources: sources, matches: matches,
            applyPolicy: { await policy.record($0) },
            migrateKeychain: { KeychainMigrationReport() },
            synthesizesInitialSync: synthesizesInitialSync,
            sleep: { try await sleeper.sleep($0) },
            contactSleep: { try await contactSleeper.sleep($0) })
    }

    /// The app's startup order: all three stores load, then sync starts.
    func launch() async {
        await loadStores()
        await startSync()
    }

    /// The app's REAL ordering: the sources store starts concurrently with sync (a live coordinator is expected to install
    /// the gate), without waiting for the first channel downloads. A startup refresh can therefore race the gate.
    func launchLikeTheApp() async {
        await preferences.load()
        await matches.load()
        sources.expectCredentialGate()
        async let started: Void = sources.start()
        await coordinator.start()
        sources.stopExpectingCredentialGate()
        await started
        await coordinator.waitForRefreshes()
    }

    /// The first half of `launch()`: the stores load (a library prepared now is what the engine first sees).
    func loadStores() async {
        await preferences.load()
        await matches.load()
        await sources.start()
    }

    /// The second half of `launch()`: sync starts.
    func startSync() async {
        await coordinator.start()
        await coordinator.waitForRefreshes()
    }

    // MARK: Actions

    let xtream = SourceDraft(
        name: "Panel", kind: .xtream, xtreamServer: "example.com:8080", xtreamUsername: "user", xtreamPassword: "pw-secret-1")
    let m3u = SourceDraft(name: "Home", kind: .m3u, m3uURL: "http://example.com/list.m3u?token=tok-secret-2")

    @discardableResult
    func add(_ draft: SourceDraft) async throws -> SourceID {
        let id = try await sources.add(draft)
        await sources.waitForRefresh(id)
        await coordinator.waitForRefreshes()
        return id
    }

    func toggleFavorite(_ id: String) {
        preferences.toggleFavorite(FavoriteTeam(key: TeamKey(leagueID: "nba", teamID: id), displayName: id, abbreviation: id))
    }

    var favorites: Set<String> { Set(preferences.preferences.favoriteTeams.map(\.key.teamID)) }

    /// `.background` flushes the debounce at once.
    func flush() async {
        await coordinator.handleScenePhase(.background)
        await coordinator.waitForRefreshes()
    }

    func active() async {
        await coordinator.handleScenePhase(.active)
        await coordinator.waitForRefreshes()
    }

    /// Delivers pending cloud changes and waits for every device's work to settle.
    func deliver(_ devices: [SyncTestDevice]) async {
        cloud.deliverPending()
        for _ in 0..<60 { await Task.yield() }
        for device in devices { await device.coordinator.waitForRefreshes() }
        for _ in 0..<60 { await Task.yield() }
    }

    func password(of id: SourceID) async -> String? {
        try? await library.secrets(for: id)?.xtreamPassword
    }

    /// The text of every sync file this device keeps on disk (never holds a secret).
    var syncFilesText: String {
        ["sync.json", "sync-secrets.json", "sources.json", "preferences.json", "overrides.json"].compactMap {
            (try? Data(contentsOf: root.appending(path: $0))).map { String(decoding: $0, as: UTF8.self) }
        }.joined(separator: "\n")
    }

    /// All bytes the key-value store holds, as text (for the "no secret on the wire" assertions).
    var wireText: String {
        SyncKeys.all.compactMap { kvs.data(forKey: $0) }.map { String(decoding: $0, as: UTF8.self) }.joined(separator: "\n")
    }
}

/// Polls until `condition` holds (real time, a few seconds at most): the listeners are asynchronous.
@MainActor
func eventually(_ message: String = "", _ condition: @MainActor () async -> Bool) async -> Bool {
    for _ in 0..<600 {
        if await condition() { return true }
        try? await Task.sleep(for: .milliseconds(5))
    }
    return false
}
