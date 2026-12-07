import CloudSync
import Foundation
import SpotterModels
import Storage

/// The sources store's credential gate, over the secrets service.
///
/// - `connectionEdited` runs BEFORE `commitValidated`: it makes the engine record the edit (so the source's
///   record carries its new stamps), then tells the service the source's current pair as a LOCAL EDIT (a new
///   fencing generation even when the stamps cannot show the edit: a path-only server, an email username, a
///   password). It is called only for connection edits, never for a rename.
/// - `commitValidated` is the only way credentials are written once the gate is installed (no direct secret
///   writes anywhere): the service writes them and satisfies the binding, and a confirmed commit uploads a
///   CloudKit record on EVERY connection-affecting edit, even when the KVS projection did not change.
/// - `sourceRemoved`: a local delete tombstones the credentials through the service (with the pre-deletion
///   `Source`); a synced delete only forgets the pair (the tombstone is already known).
extension SyncCoordinator {
    func mayRequest(sourceID: SourceID) async -> Bool {
        await waitForVerdict()  // never answer from state the first reconciliation has not yet checked
        guard verdictReady else { return false }  // the first pass ended with no reconciliation: stay denied until one succeeds
        return await service.mayRequest(sourceID: sourceID)
    }

    /// The first pass is over. Without a verdict (an aborted pass) the gate denies; waiters are released either way.
    func settleStart() {
        startSettled = true
        releaseVerdictWaiters()
    }

    func markVerdictReady() {
        verdictReady = true
        releaseVerdictWaiters()
    }

    private func releaseVerdictWaiters() {
        let waiting = verdictWaiters
        verdictWaiters = [:]
        for continuation in waiting.values { continuation.resume() }
    }

    /// Cancellation-aware, so a cancelled refresh never stays parked.
    private func waitForVerdict() async {
        guard !verdictReady, !startSettled else { return }
        let token = UUID()
        await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                if verdictReady || startSettled || Task.isCancelled {
                    continuation.resume()
                } else {
                    verdictWaiters[token] = continuation
                }
            }
        } onCancel: {
            Task { @MainActor [weak self] in self?.verdictWaiters.removeValue(forKey: token)?.resume() }
        }
    }

    func connectionEdited(_ source: Source, stampInvisible: Bool) async {
        await gate.run { await self.publishLocalLocked(rebind: false) }
        var pair = placeholderPair()
        if let document = await currentDocument(), let record = document.records[source.id],
           Self.isLive(record, in: document) {
            pair = ConfigStamps(record)
        } else if let existing = await service.state.configPairs[source.id], existing.isLocalPlaceholder {
            pair = existing
        }
        // Stamp-VISIBLE edit: the binding follows the KVS stamps (no generation bump). Only an edit the stamps
        // cannot show (path-only server, email username, ...) fences a new generation. Uploads do not depend on
        // this flag: every connection-affecting edit publishes in `commitValidated`.
        await service.setConfig(pair, for: source.id, localEdit: stampInvisible)
        await persistSecretState()
    }

    func commitValidated(secrets: SourceSecrets, for source: Source) async throws -> Bool {
        guard let pair = await service.state.configPairs[source.id] else { return false }
        let committed = try await service.commitValidated(secrets: secrets, for: source.id, stamps: pair)
        await persistSecretState()
        if committed, consent.isEnabled, !pair.isLocalPlaceholder {
            // The upload (network) never delays the user's edit.
            let task = Task { @MainActor in await self.publish(secrets, source: source, pair: pair) }
            refreshTasks.append(task)
        }
        return committed
    }

    func sourceRemoved(_ source: Source, byLocalUser: Bool) async {
        if byLocalUser {
            _ = try? await service.remove(sourceID: source.id, source: source)
        }
        await service.setConfig(nil, for: source.id)
        await persistSecretState()
        var waiting = awaitingCredentials
        waiting.remove(source.id)
        setAwaiting(waiting)
    }
}
