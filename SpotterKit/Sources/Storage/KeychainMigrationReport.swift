import Foundation

/// What one `migrateToSynchronizable()` run did, item by item.
public struct KeychainMigrationReport: Sendable, Equatable {
    /// Device-only items copied to a synchronizable item, read back and verified, then removed locally.
    public var migrated: Int
    /// Items that already had a synchronizable copy with the same value; only the local copy was removed.
    public var alreadySynced: Int
    /// Items left untouched in the device-only variant (copy, read-back or delete failed). A later run retries.
    public var failed: Int

    public init(migrated: Int = 0, alreadySynced: Int = 0, failed: Int = 0) {
        self.migrated = migrated
        self.alreadySynced = alreadySynced
        self.failed = failed
    }
}
