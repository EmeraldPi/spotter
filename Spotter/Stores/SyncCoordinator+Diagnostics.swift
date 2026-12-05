import CloudSync
import Foundation

/// Diagnostics reads for the coordinator: redacted transport outcomes and the snapshot builder. Recording never
/// changes sync behavior (the calls already swallowed these errors); the builder reads but never triggers a pass.
extension SyncCoordinator {
    func noteFetch(_ report: SyncCloudCallReport) { lastFetchReport = report }

    func noteSubscribe(_ report: SyncCloudCallReport) { lastSubscribeReport = report }

    /// Maps a transport failure to its redacted reason class. Anything unrecognized reads as `.other`.
    static func transportReason(of error: SecretsTransportError) -> SecretsTransportError.Reason {
        if case .unavailable(let reason) = error { return reason }
        return .other
    }

    /// Registers for silent push about secrets changes. Push is best-effort (polling stays the fallback), and the
    /// outcome feeds diagnostics only.
    func subscribeForPush() async {
        do {
            try await transport.subscribe()
            noteSubscribe(.subscribed(at: now()))
        } catch let error as SecretsTransportError {
            noteSubscribe(.failed(reason: Self.transportReason(of: error), at: now()))
        } catch {
            noteSubscribe(.failed(reason: .other, at: now()))
        }
    }

    /// A point-in-time, redacted picture of sync state. Reads only: no pass, fetch or write is triggered.
    func diagnosticsSnapshot() async -> SyncDiagnosticsSnapshot {
        let signedIn: Bool
        if case .available = engine.accountState { signedIn = true } else { signedIn = false }
        return SyncDiagnosticsSnapshot(
            isEnabled: isEnabled,
            availability: availability,
            accountSignedIn: signedIn,
            initialSyncSeen: engine.hasSeenInitialSync,
            pushHeld: engine.isPushHeld,
            lastSyncedAt: engine.lastSyncedAt,
            kvsKeysPresent: SyncKeys.all.filter { store.data(forKey: $0) != nil },
            localChangesPending: dirty || pendingApply != nil,
            deferredRemoteChanges: deferredChanges.count,
            sourcesAwaitingCredentials: awaitingCredentials.count,
            uploadsWaiting: await service.pendingUploads,
            syncedListPendingDelivery: pendingApply != nil,
            lastFetch: lastFetchReport,
            lastSubscribe: lastSubscribeReport,
            restoredFromCloud: restoredFromCloud,
            openConflicts: conflicts.count)
    }
}
