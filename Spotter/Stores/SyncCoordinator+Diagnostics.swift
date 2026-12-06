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

    /// The transport's own redacted code for this failure when it recorded one, else the code name of the error
    /// itself. Never a message, URL or record content.
    func failureCode(for error: any Error) -> String {
        transport.lastFailureCode ?? SyncErrorCode.name(of: error)
    }

    /// Asks the system key-value store to sync and records whether it accepted the request (diagnostics only).
    /// A refusal means the store itself is not syncing, independent of any pass, fetch or write.
    @discardableResult
    func requestSynchronize() -> Bool {
        let accepted = store.synchronize()
        lastSynchronizeAccepted = accepted
        lastSynchronizeAt = now()
        return accepted
    }

    /// Registers for silent push about secrets changes. Push is best-effort (polling stays the fallback), and the
    /// outcome feeds diagnostics only.
    func subscribeForPush() async {
        do {
            try await transport.subscribe()
            noteSubscribe(.subscribed(at: now()))
        } catch let error as SecretsTransportError {
            noteSubscribe(.failed(reason: Self.transportReason(of: error), code: failureCode(for: error), at: now()))
        } catch {
            noteSubscribe(.failed(reason: .other, code: failureCode(for: error), at: now()))
        }
    }

    /// A point-in-time, redacted picture of sync state. Reads only: no pass, fetch or write is triggered.
    func diagnosticsSnapshot() async -> SyncDiagnosticsSnapshot {
        let signedIn: Bool
        if case .available = await engine.accountState() { signedIn = true } else { signedIn = false }
        return SyncDiagnosticsSnapshot(
            isEnabled: isEnabled,
            availability: availability,
            accountSignedIn: signedIn,
            initialSyncSeen: engine.hasSeenInitialSync,
            cloudContact: engine.cloudContact,
            kvsSynchronizeAccepted: lastSynchronizeAccepted,
            pushHeld: engine.isPushHeld,
            lastSyncedAt: engine.lastSyncedAt,
            kvsKeysPresent: SyncKeys.all.filter { store.data(forKey: $0) != nil },
            lastKVSNotification: store.lastRawNotification,
            lastSynchronizeAt: lastSynchronizeAt,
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
