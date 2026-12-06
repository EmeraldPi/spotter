import CloudSync
import Foundation

/// The one contact wake per epoch. A device whose iCloud store is genuinely empty (or whose cache never fills)
/// receives no signal at all, so after a bounded wait the engine is told the wait settled and may seed.
///
/// The wait is a fallback policy, never evidence of contact: `synchronize()` returning `true` is not delivery
/// proof, and the engine still authorizes writes per key. It is the fallback for BOTH shapes of waiting: no contact
/// at all, and contact through a partial cache (only some keys cached) where a virgin sibling would otherwise wait
/// forever for a delivery that may never come. Arming is idempotent and only while eligible (not inert, started,
/// enabled, `engine.needsContactWake`, no live wake). It is armed after the first synchronize request at
/// launch, and again from the lifecycle points that can make a waiting epoch eligible (a foreground refresh, an
/// account change that reopened the wait, enabling sync); there is no polling beyond one wake per epoch.
extension SyncCoordinator {
    func armContactWake() {
        guard !isInert, started, isEnabled, engine.needsContactWake else { return }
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
            let settled = await self.gate.run { await self.settleLocked(epoch: epoch, token: token) }
            // A cancelled or superseded wake never clears its successor's handle.
            if self.contactWakeToken == token {
                self.contactWakeTask = nil
                // The wake itself found a new account (a new epoch): it leaves its successor, never nothing.
                if self.engine.contactEpoch != epoch { self.armContactWake() }
            }
            // The secrets work belongs to a wake that settled AND is still current, never to the engine's flag.
            if settled { await self.secretsCycle() }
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
    private func settleLocked(epoch: Int, token: UUID) async -> Bool {
        // A wake parked behind the gate re-checks everything once it runs: stop() and a replacement change the
        // token, a switch changes the epoch. The same check is handed to the engine (`isCurrent`), which asks it
        // again after its own suspension points, so a wake cancelled mid-settle records nothing.
        func ours() -> Bool {
            !Task.isCancelled && contactWakeToken == token && !isInert && started && isEnabled
                && epoch == engine.contactEpoch
        }
        func current() -> Bool { ours() && engine.needsContactWake }
        guard current() else { return false }
        await publishLocalLocked(rebind: true)
        guard isDeliveredOrNone, current() else { return false }
        let outcome = await engine.settleContact(epoch: epoch, local: snapshotProvider, isCurrent: { current() })
        // An outcome the engine produced is ALWAYS applied (it assumes it was), cancelled wake or not.
        if await apply(outcome, rebind: true) { await publishLocalLocked(rebind: true) }
        return outcome != nil && ours() && engine.hasSettledContact
    }
}
