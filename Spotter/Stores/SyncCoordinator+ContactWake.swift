import CloudSync
import Foundation

/// The one contact wake per epoch. A device whose iCloud store is genuinely empty (or whose cache never fills)
/// receives no signal at all, so after a bounded wait the engine is told the wait settled and may seed.
///
/// The wait is a fallback policy, never evidence of contact: `synchronize()` returning `true` is not delivery
/// proof, and the engine still authorizes writes per key. Arming is idempotent and only while eligible (not
/// inert, started, enabled, still waiting, no live wake). It is armed after the first synchronize request at
/// launch, and again from the lifecycle points that can make a waiting epoch eligible (a foreground refresh, an
/// account change that reopened the wait, enabling sync); there is no polling beyond one wake per epoch.
extension SyncCoordinator {
    func armContactWake() {
        guard !isInert, started, isEnabled, engine.isAwaitingCloudContact else { return }
        let epoch = engine.contactEpoch
        if contactWakeTask != nil {
            guard contactWakeEpoch != epoch else { return }  // the live wake already serves this epoch
            cancelContactWake()  // a superseded wake (an older epoch) is replaced
        }
        contactWakeEpoch = epoch
        let wait = contactWait
        let sleep = contactSleep
        let token = UUID()
        contactWakeToken = token
        contactWakeTask = Task { [weak self] in
            do { try await sleep(wait) } catch { return }
            guard let self, !Task.isCancelled else { return }
            await self.gate.run { await self.settleLocked(epoch: epoch) }
            // A cancelled or superseded wake never clears its successor's handle.
            if self.contactWakeToken == token { self.contactWakeTask = nil }
            if self.engine.cloudContact == .settled { await self.secretsCycle() }
        }
    }

    /// Cancels the live wake (stop and teardown).
    func cancelContactWake() {
        contactWakeTask?.cancel()
        contactWakeTask = nil
        contactWakeToken = UUID()
    }

    /// Under the serial gate: local edits first, then the engine settles THIS epoch. A stale wake (the epoch moved
    /// on, sync was turned off, a synced list is stuck) does nothing; a `nil` outcome is never applied.
    private func settleLocked(epoch: Int) async {
        guard !isInert, started, isEnabled, epoch == engine.contactEpoch, engine.isAwaitingCloudContact else { return }
        await publishLocalLocked(rebind: true)
        guard isDeliveredOrNone, epoch == engine.contactEpoch else { return }
        if await apply(await engine.settleContact(epoch: epoch, local: snapshotProvider), rebind: true) {
            await publishLocalLocked(rebind: true)
        }
    }
}
