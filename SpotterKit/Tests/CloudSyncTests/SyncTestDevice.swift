import Foundation
import SpotterModels

@testable import CloudSync

/// A shared, settable wall clock for deterministic engine tests (no real time anywhere).
final class ClockBox: @unchecked Sendable {
    private let lock = NSLock()
    private var current: Date

    init(_ start: Date = Date(timeIntervalSince1970: 1_800_000_000)) { current = start }

    var date: Date {
        get { lock.withLock { current } }
        set { lock.withLock { current = newValue } }
    }

    func advance(_ seconds: TimeInterval) { date = date.addingTimeInterval(seconds) }
}

/// Counts every call the engine makes to the key-value store, and forwards to an in-memory device.
@MainActor
final class CountingKVS: KeyValueSyncStoring {
    let inner: InMemoryKeyValueSyncStore
    private(set) var reads = 0
    private(set) var writes = 0
    private(set) var synchronizes = 0
    /// Keys whose non-removal writes are silently dropped (a per-key quota rejection).
    var rejecting: Set<String> = []

    init(_ inner: InMemoryKeyValueSyncStore) { self.inner = inner }

    var calls: Int { reads + writes + synchronizes }

    func data(forKey key: String) -> Data? {
        reads += 1
        return inner.data(forKey: key)
    }

    func set(_ data: Data?, forKey key: String) {
        writes += 1
        if data != nil, rejecting.contains(key) { return }
        inner.set(data, forKey: key)
    }

    func synchronize() -> Bool {
        synchronizes += 1
        return inner.synchronize()
    }

    var rejectedKeys: Set<String> { inner.rejectedKeys }
    var changes: AsyncStream<KeyValueSyncChange> { inner.changes }

    /// Reads without counting (test inspection).
    func peek(_ key: String) -> Data? { inner.data(forKey: key) }
}

/// One simulated device: its own KVS view, account probe, state file and engine, plus the local snapshot a
/// real app would hold. Outcomes are applied back onto the snapshot the way the coordinator would.
@MainActor
final class SyncTestDevice {
    let cloud: InMemoryCloud
    let kvs: CountingKVS
    let probe: InMemoryAccountProbe
    let flag: InMemorySyncEnabledFlag
    let store: SyncLocalStateStore
    let file: URL
    let clock: ClockBox
    let id: DeviceID
    let presaveDevice: Bool
    let engine: SyncEngine
    var local: SyncSnapshot
    var lastOutcome = SyncEngineOutcome()

    static let fingerprint = Data(repeating: 1, count: 32)

    init(
        cloud: InMemoryCloud, id: DeviceID = .new(), clock: ClockBox, local: SyncSnapshot = SyncSnapshot(),
        file: URL? = nil, flag: InMemorySyncEnabledFlag = InMemorySyncEnabledFlag(),
        account: CloudAccountState = .available(fingerprint: SyncTestDevice.fingerprint),
        kvs existing: CountingKVS? = nil, presaveDevice: Bool = false
    ) {
        self.presaveDevice = presaveDevice
        self.cloud = cloud
        self.kvs = existing ?? CountingKVS(cloud.device())
        self.probe = InMemoryAccountProbe(account)
        self.flag = flag
        self.file = file
            ?? FileManager.default.temporaryDirectory
            .appending(path: "spotter-sync-engine-\(UUID().uuidString)", directoryHint: .isDirectory)
            .appending(path: "sync.json")
        self.store = SyncLocalStateStore(fileURL: self.file, flag: flag)
        self.clock = clock
        self.id = id
        self.local = local
        let box = clock
        self.engine = SyncEngine(store: kvs, account: probe, state: store, now: { box.date })
    }

    /// A restarted process: same files, same flag, same cloud device view, fresh engine.
    func restarted(local: SyncSnapshot? = nil) -> SyncTestDevice {
        SyncTestDevice(
            cloud: cloud, id: id, clock: clock, local: local ?? self.local, file: file, flag: flag,
            account: probe.state, kvs: kvs, presaveDevice: presaveDevice)
    }

    /// Starts the engine. `awaitInitialSync` plays the part Task 9 will: when the cloud has nothing readable the
    /// engine waits, so an empty `.initialSync` is delivered (a genuinely empty account).
    @discardableResult func start(awaitInitialSync: Bool = true) async -> SyncEngineOutcome {
        if presaveDevice, !FileManager.default.fileExists(atPath: file.path) {
            // Only the seeded convergence run does this, to make UUID tie-breaks reproducible.
            try? await store.save(SyncLocalState(device: id))
        }
        var outcome = await engine.start(local: { [unowned self] in self.local }) ?? SyncEngineOutcome()
        apply(outcome)
        if awaitInitialSync, engine.isAwaitingCloudContact {
            outcome = await deliver(KeyValueSyncChange(reason: .initialSync, keys: []))
        }
        return outcome
    }

    @discardableResult func edit(_ mutate: (inout SyncSnapshot) -> Void) async -> SyncEngineOutcome {
        mutate(&local)
        let outcome = await engine.localChanged({ [unowned self] in self.local }) ?? SyncEngineOutcome()
        local.deletedSources = []
        apply(outcome)
        return outcome
    }

    @discardableResult func deliver(_ change: KeyValueSyncChange) async -> SyncEngineOutcome {
        let outcome = await engine.remoteChanged(change, local: { [unowned self] in self.local }) ?? SyncEngineOutcome()
        apply(outcome)
        return outcome
    }

    /// Processes every change already delivered to this device. Returns how many there were.
    @discardableResult func drain() async -> Int {
        let changes = kvs.inner.takeDeliveredChanges()
        for change in changes { await deliver(change) }
        return changes.count
    }

    func apply(_ outcome: SyncEngineOutcome?) {
        guard let outcome else { return }
        lastOutcome = outcome
        if let preferences = outcome.preferences { local.preferences = preferences }
        if let sources = outcome.sources { local.sources = sources }
        if let overrides = outcome.overrides { local.overrides = overrides }
    }

    // MARK: inspection

    func body<Doc: Codable & Sendable>(_ key: String, as type: Doc.Type) -> Doc? {
        guard let data = kvs.peek(key), case .readable(let envelope) = SyncEnvelope<Doc>.read(data) else { return nil }
        return envelope.body
    }

    var sourcesDoc: SourcesSyncDocument? { body(SyncKeys.sources, as: SourcesSyncDocument.self) }
    var prefsDoc: PreferencesSyncDocument? { body(SyncKeys.preferences, as: PreferencesSyncDocument.self) }
    var overridesDoc: OverridesSyncDocument? { body(SyncKeys.overrides, as: OverridesSyncDocument.self) }
}

extension SyncTestDevice {
    /// Delivers pending changes to every device and lets them react until nothing moves any more.
    static func settle(_ cloud: InMemoryCloud, _ devices: [SyncTestDevice], limit: Int = 40) async {
        for _ in 0..<limit {
            cloud.deliverPending()
            var moved = 0
            for device in devices { moved += await device.drain() }
            if moved == 0 { return }
        }
    }
}

enum SyncFixtures {
    static let devA = DeviceID(rawValue: UUID(uuidString: "00000000-0000-0000-0000-0000000000A1")!)
    static let devB = DeviceID(rawValue: UUID(uuidString: "00000000-0000-0000-0000-0000000000B2")!)
    static let devC = DeviceID(rawValue: UUID(uuidString: "00000000-0000-0000-0000-0000000000C3")!)

    static func source(_ name: String, id: SourceID = .new(), server: String? = nil) -> Source {
        Source(
            id: id, name: name, kind: server == nil ? .m3u : .xtream, xtreamServer: server.flatMap(URL.init(string:)),
            xtreamUsername: server == nil ? nil : "user", addedAt: Date(timeIntervalSince1970: 1_700_000_000))
    }

    static func team(_ league: String, _ id: String) -> FavoriteTeam {
        FavoriteTeam(key: TeamKey(leagueID: league, teamID: id), displayName: "T\(id)", abbreviation: "T\(id)")
    }

    static func pin(_ network: String, _ source: SourceID, _ key: String) -> NetworkPin {
        NetworkPin(networkKey: network, sourceID: source, channelID: ChannelID(sourceID: source, key: key))
    }

    static func snapshot(
        favorites: [FavoriteTeam] = [], sources: [Source] = [], pins: [NetworkPin] = [],
        appearance: AppearancePreference = .system
    ) -> SyncSnapshot {
        SyncSnapshot(
            preferences: Preferences(favoriteTeams: favorites, appearance: appearance), sources: sources,
            overrides: MatchOverrides(pins: pins))
    }
}
