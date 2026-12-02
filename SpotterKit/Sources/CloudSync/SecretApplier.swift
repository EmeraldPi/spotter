import Foundation

/// Why a secret record was held instead of applied. A held record shows the source as "needs login" and is
/// retried on `.active` and on every remote change; it is never an error.
public enum SecretHoldReason: Sendable, Equatable {
    /// The source's metadata has not arrived here yet.
    case metadataMissing
    /// The current metadata's connection stamps differ from the pair the credentials were written for: a
    /// connection edit happened on one side only.
    case bindingMismatch
}

/// The pure rules for applying a downloaded secret record. No I/O.
public enum SecretApplier {
    public enum Decision: Sendable, Equatable {
        /// Write the secrets to the local Keychain and record the credential revision.
        case apply
        /// A tombstone won: remove the local secrets.
        case remove
        /// Not applied now; retried later.
        case hold(SecretHoldReason)
        /// Nothing to do (already applied or uploaded this stamp, or older).
        case ignore
    }

    /// - Parameters:
    ///   - record: the downloaded record.
    ///   - kvs: the source's record in the CURRENT KVS document, or `nil` if it has none here.
    ///   - applied: the stamp of the last record this device uploaded or applied for the source.
    ///
    /// A record applies only when the current metadata's server and username stamps EQUAL the pair it carries.
    /// Any local connection edit advances one of those stamps first, so the record is held and nothing from the
    /// old connection reaches the new one. Names, enabled flags and the like are not part of the binding.
    public static func decide(record: SecretRecord, kvs: SourceSyncRecord?, applied: SyncStamp?) -> Decision {
        if let applied, record.stamp <= applied { return .ignore }
        if record.isDeleted { return .remove }
        guard let kvs else { return .hold(.metadataMissing) }
        return record.configStamps == ConfigStamps(kvs) ? .apply : .hold(.bindingMismatch)
    }
}
