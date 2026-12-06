import Foundation

/// One device's view of an `InMemoryCloud`. Create it through `InMemoryCloud.device()`.
@MainActor
public final class InMemoryKeyValueSyncStore: KeyValueSyncStoring {
    struct Pending {
        /// The first sync has not been delivered yet. It is delivered even when no key exists (an empty account).
        var initialSyncPending = false
        var initial: Set<String> = []
        var server: Set<String> = []
        var quota: Set<String> = []
        /// `nil` = no account change pending; an empty set still reports a change (the server was empty).
        var account: Set<String>?

        mutating func noteServerChange(_ key: String) {
            // A device that has not completed its first sync gets everything as one initial sync.
            if initialSyncPending { initial.insert(key) } else { server.insert(key) }
        }
    }

    public let changes: AsyncStream<KeyValueSyncChange>
    /// How many times `synchronize()` was called.
    public private(set) var synchronizeCount = 0
    public private(set) var rejectedKeys: Set<String> = []
    /// The last change emitted through the stream (diagnostics only): the fake's stand-in for a system
    /// notification. Counts and codes only.
    public private(set) var lastRawNotification: KVSNotificationRecord?

    private let continuation: AsyncStream<KeyValueSyncChange>.Continuation
    private weak var cloud: InMemoryCloud?
    private var local: [String: Data] = [:]
    var pending = Pending()
    private var delivered: [KeyValueSyncChange] = []

    init(cloud: InMemoryCloud) {
        self.cloud = cloud
        (changes, continuation) = AsyncStream.makeStream(of: KeyValueSyncChange.self)
    }

    public func data(forKey key: String) -> Data? {
        guard SyncKeys.isAllowed(key) else {
            rejectedKeys.insert(key)
            return nil
        }
        return local[key]
    }

    public func set(_ data: Data?, forKey key: String) {
        guard SyncKeys.isAllowed(key) else {
            rejectedKeys.insert(key)
            return
        }
        guard let cloud else { return }
        if data != nil, cloud.quotaExceeded {
            pending.quota.insert(key)
            return
        }
        local[key] = data
        // A device's own newer write supersedes anything still queued for it on that key.
        pending.server.remove(key)
        pending.initial.remove(key)
        cloud.write(data, forKey: key, from: self)
    }

    @discardableResult public func synchronize() -> Bool {
        synchronizeCount += 1
        return true
    }

    /// Changes delivered since the last call, oldest first. Lets tests assert without awaiting the stream.
    public func takeDeliveredChanges() -> [KeyValueSyncChange] {
        defer { delivered.removeAll() }
        return delivered
    }

    // MARK: Cloud-side hooks

    /// Copies the server's values into the local cache with nothing pending (used by `silentlyPrefilledDevice`).
    func prefill(from server: [String: Data]) {
        local = server
    }

    func deliver(server: [String: Data]) {
        if let keys = pending.account {
            emit(.accountChange, keys)
            pending.account = nil
        }
        if pending.initialSyncPending {
            apply(pending.initial, from: server)
            emit(.initialSync, pending.initial)
            pending.initial = []
            pending.initialSyncPending = false
        }
        if !pending.server.isEmpty {
            apply(pending.server, from: server)
            emit(.serverChange, pending.server)
            pending.server = []
        }
        if !pending.quota.isEmpty {
            emit(.quotaViolation, pending.quota)
            pending.quota = []
        }
    }

    func resetForAccountSwitch(previousServerKeys: Set<String>) {
        pending.account = previousServerKeys.union(local.keys)
        pending.initial = []
        pending.initialSyncPending = false
        pending.server = []
        // A quota failure belongs to the old account's store; it must not surface on the new one.
        pending.quota = []
        local = [:]
    }

    private func apply(_ keys: Set<String>, from server: [String: Data]) {
        for key in keys { local[key] = server[key] }
    }

    private func emit(_ reason: KeyValueSyncChange.Reason, _ keys: Set<String>) {
        let change = KeyValueSyncChange(reason: reason, keys: keys.sorted())
        delivered.append(change)
        lastRawNotification = KVSNotificationRecord(reasonCode: reasonCode(for: reason), keyCount: keys.count, at: Date())
        continuation.yield(change)
    }

    private func reasonCode(for reason: KeyValueSyncChange.Reason) -> Int {
        switch reason {
        case .serverChange: 0
        case .initialSync: 1
        case .quotaViolation: 2
        case .accountChange: 3
        }
    }
}
