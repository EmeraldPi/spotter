import Foundation

/// A shared in-memory stand-in for iCloud key-value storage, for tests and the demo.
///
/// Models the properties sync correctness depends on: a write lands on the server at once and is last-writer-
/// wins per key; OTHER devices learn of it only when `deliverPending()` runs; the writing device is never
/// told about its own write. A device created after data exists gets it as one `.initialSync`.
@MainActor
public final class InMemoryCloud {
    /// While `true`, non-removal writes are rejected and the writer gets a `.quotaViolation` on delivery.
    public var quotaExceeded = false

    private var server: [String: Data] = [:]
    private var devices: [InMemoryKeyValueSyncStore] = []

    public init() {}

    /// A new device always gets an `.initialSync` when the cloud already holds data. Pass
    /// `startsWithInitialSync: true` to also get one (with no keys) from an empty cloud, as a real first
    /// sync of an empty account does.
    public func device(startsWithInitialSync: Bool = false) -> InMemoryKeyValueSyncStore {
        let device = InMemoryKeyValueSyncStore(cloud: self)
        if startsWithInitialSync || !server.isEmpty {
            device.pending.initialSyncPending = true
            device.pending.initial = Set(server.keys)
        }
        devices.append(device)
        return device
    }

    /// A new device whose local cache already equals the server NOW and that is owed no `.initialSync`: the
    /// values were in the cache at launch and the system never said so (the field shape this fake exists to
    /// model). Later server changes reach it as ordinary `.serverChange` deliveries.
    public func silentlyPrefilledDevice() -> InMemoryKeyValueSyncStore {
        let device = InMemoryKeyValueSyncStore(cloud: self)
        device.prefill(from: server)
        devices.append(device)
        return device
    }

    /// Copies the server's current values into `device`'s cache with NO notification (the system never says so): a
    /// sibling key that "appears" in the cache silently after launch. Notifications already queued stay queued.
    public func silentlyRefill(_ device: InMemoryKeyValueSyncStore) {
        device.prefill(from: server)
    }

    /// Delivers every queued change to its device, in a fixed order.
    public func deliverPending() {
        for device in devices { device.deliver(server: server) }
    }

    /// The account changes: the server and every device's local copy are emptied, and each device is told
    /// `.accountChange` on the next delivery (keys: what existed before).
    public func switchAccount() {
        let previous = Set(server.keys)
        server = [:]
        for device in devices { device.resetForAccountSwitch(previousServerKeys: previous) }
    }

    func write(_ data: Data?, forKey key: String, from writer: InMemoryKeyValueSyncStore) {
        server[key] = data
        for device in devices where device !== writer { device.pending.noteServerChange(key) }
    }
}
