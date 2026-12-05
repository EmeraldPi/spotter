import Foundation

/// One batch of key-value changes the system (or the in-memory fake) reports to this device.
public struct KeyValueSyncChange: Sendable, Equatable {
    public enum Reason: Sendable, Equatable {
        /// Another device wrote these keys.
        case serverChange
        /// First sync on this device: the server's values arrived.
        case initialSync
        /// A local write was rejected for exceeding the store's quota.
        case quotaViolation
        /// The iCloud account changed; everything may differ.
        case accountChange
    }

    public let reason: Reason
    public let keys: [String]

    public init(reason: Reason, keys: [String]) {
        self.reason = reason
        self.keys = keys
    }

    /// Keeps only allowlisted keys. A change left with no keys is dropped, except account changes, initial syncs
    /// (the readiness signal, even for an empty account) and quota violations, which matter even with no keys (a quota violation bypasses key filtering entirely).
    public func allowlisted() -> KeyValueSyncChange? {
        // A quota notification is store-wide: it passes through whatever keys it names (or none).
        if reason == .quotaViolation { return self }
        let kept = keys.filter(SyncKeys.isAllowed)
        // An initial sync is the readiness signal, so it survives with no keys (an empty account); the
        // allowlist only governs which keys it may name.
        if kept.isEmpty, reason != .accountChange, reason != .initialSync { return nil }
        return KeyValueSyncChange(reason: reason, keys: kept)
    }

    /// Maps the system's change-reason codes (`NSUbiquitousKeyValueStore*Change`: 0 server, 1 initial sync,
    /// 2 quota violation, 3 account). Any other code is unknown and yields `nil`, never a guess.
    public init?(reasonCode: Int, keys: [String]) {
        switch reasonCode {
        case 0: self.init(reason: .serverChange, keys: keys)
        case 1: self.init(reason: .initialSync, keys: keys)
        case 2: self.init(reason: .quotaViolation, keys: keys)
        case 3: self.init(reason: .accountChange, keys: keys)
        default: return nil
        }
    }
}
