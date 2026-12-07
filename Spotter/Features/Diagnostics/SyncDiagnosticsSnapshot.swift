import CloudSync
import Foundation

/// Everything the Sync diagnostics screen shows, as plain redacted values: counts, key names, reason classes and
/// timestamps. No record, secret, URL or Error ever reaches this type.
struct SyncDiagnosticsSnapshot: Equatable {
    var isEnabled: Bool
    var availability: SyncAvailability
    var accountSignedIn: Bool
    var initialSyncSeen: Bool
    /// Why the engine considers this device in contact with iCloud (`nil` = still waiting). A healthy device may
    /// never see a handshake again, so waiting is derived from this, not from `initialSyncSeen`.
    var cloudContact: SyncContactReason?
    var kvsSynchronizeAccepted: Bool?
    var pushHeld: Bool
    var lastSyncedAt: Date?
    /// The subset of `SyncKeys.all` currently present locally (key names are fixed constants, never content).
    var kvsKeysPresent: [String]
    /// The last raw key-value notification the store received, or `nil` when none has arrived yet. Counts and
    /// codes only — the direct answer to "is the system talking to us at all?".
    var lastKVSNotification: KVSNotificationRecord?
    /// When the last sync request was made, if any.
    var lastSynchronizeAt: Date?
    var localChangesPending: Bool
    var deferredRemoteChanges: Int
    var sourcesAwaitingCredentials: Int
    var uploadsWaiting: Int
    var syncedListPendingDelivery: Bool
    var lastFetch: SyncCloudCallReport?
    var lastSubscribe: SyncCloudCallReport?
    var restoredFromCloud: Bool
    var openConflicts: Int
}
