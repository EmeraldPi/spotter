import Foundation

/// The one adapter over `NSUbiquitousKeyValueStore`; no other file names it. Not covered by unit tests (the
/// real store needs an iCloud account); the owner device checklist covers it.
///
/// The change observer is registered in `init`, and `synchronize()` is the only place the system store is
/// asked to sync, so the first `synchronize()` can never run before the observer exists and an initial-sync
/// notification cannot be missed.
@MainActor
public final class UbiquitousKeyValueStore: KeyValueSyncStoring {
    public let changes: AsyncStream<KeyValueSyncChange>
    public private(set) var rejectedKeys: Set<String> = []

    private let store: NSUbiquitousKeyValueStore
    private let continuation: AsyncStream<KeyValueSyncChange>.Continuation
    private nonisolated(unsafe) var observer: (any NSObjectProtocol)?
    /// The last raw system notification, recorded before allowlist filtering (diagnostics only). Lock-protected:
    /// the observer closure runs on the posting thread, while diagnostics reads on the main actor.
    private nonisolated(unsafe) let noteLock = NSLock()
    private nonisolated(unsafe) var _lastRawNotification: KVSNotificationRecord?

    public init(store: NSUbiquitousKeyValueStore = .default) {
        self.store = store
        let (stream, continuation) = AsyncStream.makeStream(of: KeyValueSyncChange.self)
        self.changes = stream
        self.continuation = continuation
        // queue: nil delivers on the posting thread. Only Sendable values (an Int code and [String] keys) are
        // pulled out of the notification before they cross into the stream; no GCD, no main-actor hop needed.
        observer = NotificationCenter.default.addObserver(
            forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification, object: store, queue: nil
        ) { [weak self] notification in
            let info = notification.userInfo
            let code = (info?[NSUbiquitousKeyValueStoreChangeReasonKey] as? NSNumber)?.intValue
            let keys = info?[NSUbiquitousKeyValueStoreChangedKeysKey] as? [String] ?? []
            self?.noteRaw(code: code, keyCount: keys.count)
            // Keys outside the allowlist are never reported onward.
            guard let code, let change = KeyValueSyncChange(reasonCode: code, keys: keys)?.allowlisted() else { return }
            self?.continuation.yield(change)
        }
    }

    deinit {
        if let observer { NotificationCenter.default.removeObserver(observer) }
        continuation.finish()
    }

    public func data(forKey key: String) -> Data? {
        guard SyncKeys.isAllowed(key) else {
            rejectedKeys.insert(key)
            return nil
        }
        return store.data(forKey: key)
    }

    public func set(_ data: Data?, forKey key: String) {
        guard SyncKeys.isAllowed(key) else {
            rejectedKeys.insert(key)
            return
        }
        if let data { store.set(data, forKey: key) } else { store.removeObject(forKey: key) }
    }

    @discardableResult public func synchronize() -> Bool { store.synchronize() }

    /// The last raw system notification, or `nil` when none has arrived yet. Counts only, never key names.
    public var lastRawNotification: KVSNotificationRecord? {
        noteLock.withLock { _lastRawNotification }
    }

    private nonisolated func noteRaw(code: Int?, keyCount: Int) {
        noteLock.withLock {
            _lastRawNotification = KVSNotificationRecord(reasonCode: code, keyCount: keyCount, at: Date())
        }
    }
}
