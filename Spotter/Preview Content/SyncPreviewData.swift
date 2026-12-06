#if DEBUG
import CloudSync
import Foundation

/// Fixed iCloud sync states for DEBUG demos and previews. Never touches iCloud, the Keychain or the network:
/// the coordinator is the inert one over an in-memory cloud, and the section shows these values instead of its state.
@MainActor
enum SyncPreviewData {
    static let conflict = SyncConflict(
        sourceID: PreviewData.demoSourceA.id, field: .xtreamServer,
        kept: SyncConflict.displayServer(URL(string: "http://demo.invalid:8080/get.php?username=demo&password=hunter2")),
        other: SyncConflict.displayServer(URL(string: "https://panel.example.com/player_api.php")),
        detectedAt: Date(timeIntervalSince1970: 1_800_000_000))

    /// The demo's fixed instant (never the wall clock), so captures and tests read the same on every run.
    static let demoInstant = Date(timeIntervalSince1970: 1_800_000_000)

    enum SyncDiagnosticsScenario {
        /// The stuck phone: enabled, signed in, still waiting for iCloud's first handshake.
        case syncing
        case upToDate
        case unavailable
        case fetchFailed
    }

    static func diagnosticsSnapshot(for scenario: SyncDiagnosticsScenario) -> SyncDiagnosticsSnapshot {
        switch scenario {
        case .syncing:
            SyncDiagnosticsSnapshot(
                isEnabled: true, availability: .syncing, accountSignedIn: true, initialSyncSeen: false, cloudContact: nil,
                kvsSynchronizeAccepted: true, pushHeld: false, lastSyncedAt: nil, kvsKeysPresent: [],
                lastKVSNotification: nil, lastSynchronizeAt: demoInstant, localChangesPending: false,
                deferredRemoteChanges: 0, sourcesAwaitingCredentials: 0, uploadsWaiting: 0,
                syncedListPendingDelivery: false, lastFetch: nil, lastSubscribe: nil,
                restoredFromCloud: false, openConflicts: 0)
        case .upToDate:
            SyncDiagnosticsSnapshot(
                isEnabled: true, availability: .upToDate(demoInstant), accountSignedIn: true, initialSyncSeen: true, cloudContact: .initialSync,
                kvsSynchronizeAccepted: true, pushHeld: false, lastSyncedAt: demoInstant, kvsKeysPresent: SyncKeys.all,
                lastKVSNotification: KVSNotificationRecord(reasonCode: 1, keyCount: 3, at: demoInstant),
                lastSynchronizeAt: demoInstant,
                localChangesPending: false, deferredRemoteChanges: 0, sourcesAwaitingCredentials: 0,
                uploadsWaiting: 0, syncedListPendingDelivery: false,
                lastFetch: .fetched(count: 3, at: demoInstant),
                lastSubscribe: .subscribed(at: demoInstant),
                restoredFromCloud: false, openConflicts: 0)
        case .unavailable:
            SyncDiagnosticsSnapshot(
                isEnabled: true, availability: .unavailable, accountSignedIn: false, initialSyncSeen: false, cloudContact: nil,
                kvsSynchronizeAccepted: true, pushHeld: false, lastSyncedAt: nil, kvsKeysPresent: [],
                lastKVSNotification: nil, lastSynchronizeAt: nil, localChangesPending: true,
                deferredRemoteChanges: 0, sourcesAwaitingCredentials: 0, uploadsWaiting: 0,
                syncedListPendingDelivery: false, lastFetch: nil, lastSubscribe: nil,
                restoredFromCloud: false, openConflicts: 0)
        case .fetchFailed:
            SyncDiagnosticsSnapshot(
                isEnabled: true, availability: .syncing, accountSignedIn: true, initialSyncSeen: true, cloudContact: .signal,
                kvsSynchronizeAccepted: true, pushHeld: false, lastSyncedAt: demoInstant.addingTimeInterval(-3600),
                kvsKeysPresent: [SyncKeys.preferences],
                lastKVSNotification: KVSNotificationRecord(reasonCode: 0, keyCount: 1, at: demoInstant),
                lastSynchronizeAt: demoInstant, localChangesPending: true,
                deferredRemoteChanges: 1, sourcesAwaitingCredentials: 2, uploadsWaiting: 1,
                syncedListPendingDelivery: true,
                lastFetch: .failed(reason: .network, code: "CKError networkFailure", at: demoInstant),
                lastSubscribe: .subscribed(at: demoInstant.addingTimeInterval(-3600)),
                restoredFromCloud: false, openConflicts: 0)
        }
    }

    static func snapshot(for scenario: SyncDemoArgument.Scenario) -> SyncSettingsSnapshot {
        switch scenario {
        case .conflict:
            SyncSettingsSnapshot(isEnabled: true, availability: .upToDate(demoInstant.addingTimeInterval(-300)), conflicts: [conflict])
        case .unavailable:
            SyncSettingsSnapshot(isEnabled: true, availability: .unavailable, conflicts: [])
        case .quota:
            SyncSettingsSnapshot(isEnabled: true, availability: .problem(.quotaExceeded), conflicts: [])
        case .off:
            SyncSettingsSnapshot(isEnabled: false, availability: .disabled, conflicts: [])
        }
    }

    static func coordinator() -> SyncCoordinator {
        SyncCoordinator.disabled(
            preferences: PreviewData.preferencesStore(PreviewData.preferences),
            sources: PreviewData.demoSourcesStore(), matches: PreviewData.matchStore())
    }
}
#endif
