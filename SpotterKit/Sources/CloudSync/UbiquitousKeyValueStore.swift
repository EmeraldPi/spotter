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

    public init(store: NSUbiquitousKeyValueStore = .default) {
        self.store = store
        let (stream, continuation) = AsyncStream.makeStream(of: KeyValueSyncChange.self)
        self.changes = stream
        self.continuation = continuation
        // queue: nil delivers on the posting thread. Only Sendable values (an Int code and [String] keys) are
        // pulled out of the notification before they cross into the stream; no GCD, no main-actor hop needed.
        observer = NotificationCenter.default.addObserver(
            forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification, object: store, queue: nil
        ) { notification in
            let info = notification.userInfo
            let code = (info?[NSUbiquitousKeyValueStoreChangeReasonKey] as? NSNumber)?.intValue
            let keys = info?[NSUbiquitousKeyValueStoreChangedKeysKey] as? [String] ?? []
            // Keys outside the allowlist are never reported onward.
            guard let code, let change = KeyValueSyncChange(reasonCode: code, keys: keys)?.allowlisted() else { return }
            continuation.yield(change)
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
}
