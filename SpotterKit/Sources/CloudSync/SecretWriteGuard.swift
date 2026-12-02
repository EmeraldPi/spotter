import Foundation

/// The conditional-write rule every transport applies before it writes a secret record. Pure.
///
/// The plain LWW stamp of the EXISTING record is read and compared BEFORE anything else is decoded, so an
/// existing record that is newer but undecodable (a newer schema, damage) is never overwritten by an older
/// write. If the existing stamp itself is unreadable the write fails closed: the existing record is kept.
public enum SecretWriteGuard {
    public enum Decision: Sendable, Equatable {
        case write
        /// The identical stamp is already stored.
        case alreadySaved
        /// A strictly newer, readable record exists.
        case stale(current: SecretRecord)
        /// The existing record cannot be read well enough to be compared or returned: keep it.
        case unreadable
    }

    public static func decide(existing: SecretRecordFields?, incoming: SecretRecord) -> Decision {
        guard let existing else { return .write }
        guard let stamp = try? SyncCoding.decode(SyncStamp.self, from: existing.stamp) else { return .unreadable }
        if stamp == incoming.stamp { return .alreadySaved }
        if stamp < incoming.stamp { return .write }
        guard let current = try? SecretRecord(fields: existing) else { return .unreadable }
        return .stale(current: current)
    }
}
