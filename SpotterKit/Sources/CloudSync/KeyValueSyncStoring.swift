import Foundation

/// The seam over iCloud key-value storage. The real adapter is `UbiquitousKeyValueStore`; tests use
/// `InMemoryCloud` devices.
///
/// Semantics both implementations share: a device reads its own writes immediately; changes made by OTHER
/// devices arrive later through `changes`; a device is never told about its own writes (no echo).
@MainActor
public protocol KeyValueSyncStoring: AnyObject {
    func data(forKey key: String) -> Data?
    /// `nil` removes the key. A write the store rejects (quota) leaves the stored bytes untouched. Only
    /// `SyncKeys.all` may be written: every other key is ignored, never stored, and recorded in `rejectedKeys`.
    func set(_ data: Data?, forKey key: String)
    /// Asks the system to sync soon. `false` means it could not be requested, not that data is lost.
    @discardableResult func synchronize() -> Bool
    /// Keys (names only, never values) a caller tried to write or read that are not on the allowlist.
    var rejectedKeys: Set<String> { get }
    /// Single-consumer stream of changes reported to this device.
    var changes: AsyncStream<KeyValueSyncChange> { get }
}
