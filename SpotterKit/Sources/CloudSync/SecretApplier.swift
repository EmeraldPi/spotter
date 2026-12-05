import Foundation

/// Why a secret record was held instead of applied. A held record shows the source as "needs login" and is
/// retried on `.active` and on every remote change; it is never an error.
public enum SecretHoldReason: Sendable, Equatable {
    /// The source's metadata has not arrived here yet.
    case metadataMissing
    /// The current metadata's connection stamps differ from the pair the record was written for: a
    /// connection edit happened on one side only.
    case bindingMismatch
    /// This device holds a local connection edit that has not been confirmed in the cloud yet. The incoming
    /// record is neither adopted nor dropped: it is re-evaluated after the next confirmed upload.
    case localEditPending
}

/// The pure rules for applying a downloaded secret record. No I/O.
public enum SecretApplier {
    public enum Decision: Sendable, Equatable {
        /// A NEWER record under a matching binding: adopt the whole connection (secrets and supplements)
        /// atomically.
        case apply
        /// An older or equal record under a matching binding: write no secrets; only fill supplement fields
        /// the local source is missing.
        case fillOnly
        /// A tombstone for this connection (or for a source that no longer exists here): remove the secrets.
        case remove
        /// Not applied now; retried later.
        case hold(SecretHoldReason)
        /// Nothing to do.
        case ignore
    }

    /// - Parameters:
    ///   - record: the downloaded record.
    ///   - kvs: the source's record in the CURRENT KVS document, or `nil` if it has none here.
    ///   - kvsTombstoned: the KVS document holds an explicit tombstone for the source. An ABSENT KVS record is
    ///     not proof the source is gone (it may simply not have arrived), so only an explicit tombstone counts.
    ///   - applied: the stamp of the last record this device uploaded or successfully applied for the source.
    ///
    /// A record acts only when the current metadata's server and username stamps EQUAL the pair it carries.
    /// Tombstones carry their pair too: credentials are removed only on a pair match with the live source, or
    /// when there is no local source at all, never on a mismatch (the user may have validated a different
    /// connection since), and never on unknown metadata: with neither a KVS record nor an explicit KVS tombstone
    /// the record is held. Task 9 applies the KVS deletion and this removal together.
    public static func decide(
        record: SecretRecord, kvs: SourceSyncRecord?, kvsTombstoned: Bool = false, applied: SyncStamp?
    ) -> Decision {
        let newer = applied.map { record.stamp > $0 } ?? true
        if record.isDeleted {
            guard newer else { return .ignore }
            if let kvs { return record.configStamps == ConfigStamps(kvs) ? .remove : .hold(.bindingMismatch) }
            return kvsTombstoned ? .remove : .hold(.metadataMissing)
        }
        guard let kvs else { return newer ? .hold(.metadataMissing) : .ignore }
        guard record.configStamps == ConfigStamps(kvs) else { return newer ? .hold(.bindingMismatch) : .ignore }
        return newer ? .apply : .fillOnly
    }
}
