import Foundation
import SpotterModels
import Storage

/// Pull, merge, report, push: the whole sync algorithm over the key-value seam, with no UI and no Keychain.
///
/// ## Contract for the coordinator (Task 9)
/// - Call `start(local:)` first. It loads `SyncLocalState`, SAVES IT AT ONCE (so the `DeviceID` is stable on disk
///   before anything is stamped), builds the clock from the persisted `lastStamp` and syncs. Every other call is
///   inert before `start`.
/// - Every stamp comes from `stamp()`, which ticks the clock and persists `lastStamp` BEFORE returning it
///   (write-ahead). Nothing else can obtain a stamp, so a restart can never reissue one. If that save fails the
///   engine carries on (best effort; the in-memory clock still never goes backwards).
/// - Report local edits with `localChanged(_:)` and key-value notifications with `remoteChanged(_:local:)`; apply
///   each returned `SyncEngineOutcome` to the local stores (keep-local rules on top, Task 8/9). The engine assumes
///   the outcome was applied: its notion of "what the local stores held last" moves to the outcome's values.
/// - Calls are serialized internally (an operation awaits the state store), so they may be issued concurrently.
///   Every entry point takes a snapshot PROVIDER (`SyncSnapshotProvider`), evaluated UNDER the serial gate, never
///   a value captured before the call: a queued call would otherwise diff a stale local view and tombstone what
///   another pass just added. (Plan Task 6 API text `start(local:)` etc. takes a snapshot value; this is the
///   amendment: `local:` is a `@MainActor () -> SyncSnapshot`.)
/// - Each outcome carries `generation`, the engine epoch the pass STARTED in (bumped by `start`, an account switch
///   and `setEnabled`). If the epoch changes during a pass (the account moved under a push), the pass returns `nil`
///   instead: nothing from it is applied, and the next trigger reports the changes again (the engine arms a
///   snapshot-relative pass for exactly that). Appliers (Task 9) MUST also discard an outcome whose `generation`
///   differs from the engine's current `generation` by the time they apply it.
/// - The engine never seeds or pushes before it is in CLOUD CONTACT (`SyncContactGate`): an `.initialSync`,
///   `.serverChange` or `.accountChange` delivered this epoch, bytes already present in the local key-value cache
///   (trusted only until an account switch), or the coordinator's one-shot `settleContact` wake after a bounded
///   wait (a genuinely empty or silent store). The gate is evaluated AFTER the account check (so an event that
///   reveals a new account opens it for that account), latches the first reason for the epoch, and starts a new
///   epoch at `start` and every account change. A key with no known content is written (seeded) only when it is
///   authorized: its own bytes are cached, its own delivery arrived, a full download was reported, or the wait
///   settled; one cached key never authorizes writes to an absent sibling. An unavailable account makes no cloud
///   call at all.
///
/// ## Rules the engine enforces
/// - First join (no stored document for a key) uses `joining`, never a merge against a seed, so local defaults
///   cannot outrank cloud values and absence is never deletion. A tombstone is created only for a source the
///   caller reports as deleted (or one that vanishes between two `localChanged` snapshots), never for one that is
///   merely missing (purge shape).
/// - Every pass reads, merges and only then writes, and writes a key only when its canonical body bytes differ from
///   the remote's (no ping-pong). Tombstones older than 90 days are pruned before every compare/write.
/// - DISABLED makes no key-value call at all (documents already joined keep stamping locally, so a later
///   re-enable merges). UNAVAILABLE and a held (unreadable) consent make no cloud call either.
/// - An account switch (D4) drops merge bases and conflict rows and pulls only: no write until the next explicit
///   local edit. Every push re-checks the account right before writing (the fence).
/// - Quota and newer-schema keys are never overwritten; they only set `availability`. A newer-schema sources key
///   makes the whole sources domain read-only: no tombstones and no pin changes are derived from it.
/// - Pins of a source are tombstoned only when the MERGED sources document deletes it (tombstone present and
///   winning), never on the strength of a local or queued delete that may lose.
///
/// ## Split persistence
/// A pass works on a copy of the committed state. Every save made during the pass (the write-ahead stamp saves
/// and the pre-push save) writes the committed, PRE-PASS documents and bases with only `lastStamp` advanced.
/// The full post-pass state is adopted and saved only after the push succeeded (or when there is nothing to push,
/// or pushes are held after an account switch: pull-only). Why: a stamp that was never pushed never left the
/// device, so it cannot be reused against anything; and a tombstone the pass created is never persisted unless
/// it reached the cloud, so a push failure followed by a failed save cannot leave it behind for a later account.
/// If the pre-push save fails, nothing is pushed. A failed pass (quota, undurable stamp) returns an outcome with
/// NO store payload and no conflict rows; the retry recomputes from the then-current snapshot. Recorded local
/// edits (and deletions reported through `deletedSources` on any entry point) are durable intents and are saved
/// before the pass.
@MainActor
public final class SyncEngine {
    public private(set) var availability: SyncAvailability = .unavailable
    /// Open conflict rows (also persisted in `SyncLocalState`).
    public var conflicts: [SyncConflict] { state.conflicts }
    /// True until the engine is in cloud contact for this epoch (it neither seeds nor pushes meanwhile).
    public var isAwaitingCloudContact: Bool { started && contact.latched == nil && contact.signal == nil }
    /// Why the gate is open for this epoch (diagnostics), `nil` while waiting.
    public var cloudContact: SyncContactReason? { contact.latched }
    /// True once the bounded wait settled this epoch (so every virgin key may now be seeded).
    public var hasSettledContact: Bool { contact.settled }
    /// True while a key has not been PROCESSED by a completed pass although contact is open: a partial cache (say
    /// only the sources key arrived). Processed means a stored document (joined or seeded) or a delivery of its own
    /// this epoch; mere byte presence does not count, so a sibling that fills the cache silently, with no signal, is
    /// still read and joined by the wake instead of being declared handled.
    public var hasDeferredKeys: Bool {
        guard started, contact.latched != nil, !contact.settled, !contact.authorizesAll else { return false }
        return SyncKeys.all.contains { state.documents[$0] == nil && !contact.authorizedKeys.contains($0) }
    }
    /// Whether the coordinator's one-shot wake is still useful: nothing opened the gate yet, or contact is open
    /// through a partial cache and a sibling key waits for its own delivery (the settle is its fallback).
    public var needsContactWake: Bool { started && !contact.settled && (isAwaitingCloudContact || hasDeferredKeys) }
    /// Bumped by `start` and every account switch; the contact wake carries it so a stale wake is inert.
    public private(set) var contactEpoch = 0
    /// True once an `.initialSync` was observed (diagnostics only; no longer gates on its own).
    public var hasSeenInitialSync: Bool { initialSyncSeen }
    /// The last time a pass finished cleanly, if any (diagnostics only; the Settings footer reads `availability`).
    public var lastSyncedAt: Date? { state.lastSyncedAt }
    /// The current iCloud account state (diagnostics only; passes read it through `checkAccount`).
    public func accountState() async -> CloudAccountState { await account.current() }
    /// True while pushes are held after an account switch, until the next explicit local edit.
    public var isPushHeld: Bool { state.bases[SyncEngineStateKeys.pushHold] != nil }
    /// The canonical document bodies this device holds, by KVS key (for convergence checks).
    var documents: [String: Data] { state.documents }
    /// Test seam: called each time the serial gate is released (proves a queued call waited its turn).
    var gateReleasedForTesting: (@MainActor () -> Void)?
    /// Test seam: awaited by every operation right after it takes the gate, before it does anything else (lets a
    /// test hold the gate for exactly as long as it wants, with no timing involved).
    var gateAcquiredForTesting: (@MainActor () async -> Void)?
    /// Test seam: called when an operation parks behind the gate (it has not evaluated its snapshot provider).
    var gateParkedForTesting: (@MainActor () -> Void)?
    /// Test seams: whether an operation holds the gate and how many are queued behind it.
    var isGateHeld: Bool { locked }
    var waitingOperations: Int { waiters.count }
    /// Test seam: the newest stamp this engine has issued (in memory, durable or not).
    var lastIssuedStampForTesting: SyncStamp? { state.lastStamp }
    /// Test seam: whether the most recent state save failed (cleared by the next successful save).
    var durabilityFailedForTesting: Bool { durabilityFailed }
    /// Test seam: runs right before the engine writes, after it decided to (used to flip the account mid-push).
    var beforePushForTesting: (@MainActor () -> Void)?

    private let kvs: any KeyValueSyncStoring
    private let account: any CloudAccountProbing
    private let stateStore: SyncLocalStateStore
    private let now: @Sendable () -> Date

    private var state = SyncLocalState()
    private var consent: SyncConsent = .held
    private var clock = HybridClock(device: .new(), last: nil)
    private var started = false
    private var initialSyncSeen = false
    private var contact = SyncContactGate()
    /// Set by `accountChangeAnnounced()`; cleared by the switch itself (and `start`). While set, every push is fenced.
    private var switchAnnounced = false
    /// Announcement identities. Every announced account change carries the caller's increasing id; a switch (from a
    /// forced `.accountChange`, a fenced in-flight push, or a probe-detected fingerprint change) consumes every
    /// announcement known at that moment, and a later request to apply an already-consumed announcement is a no-op.
    private var announcedID = 0
    private var consumedID = 0
    /// Set only while `settleContact` runs: whether the wake that asked still owns this pass, and the gate as it was.
    private var ownership: (@MainActor () -> Bool)?
    private var settleRollback: SyncContactGate?
    private var pendingFresh = false
    /// True while the last state save failed (cleared by the next successful save). Observable in tests only.
    private var durabilityFailed = false
    /// Set when the most recent pass failed (quota or undurable stamp) and so delivered no store payload.
    private var passFailed = false
    /// Set by every account switch; cleared by a successful save, so no return path can leave a switch unsaved.
    private var switchUnsaved = false
    /// Bumped by `start`, an account switch and `setEnabled`; stamped onto every outcome.
    public private(set) var generation = 0
    private var lastLocal: SyncSnapshot?
    private var opStamp: SyncStamp?
    /// Set for the duration of a sync pass: the state as it was before the pass (see "Split persistence").
    private var passCommitted: SyncLocalState?
    private var locked = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    public init(
        store: any KeyValueSyncStoring, account: any CloudAccountProbing, state: SyncLocalStateStore,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.kvs = store
        self.account = account
        self.stateStore = state
        self.now = now
    }

    // MARK: Public API

    /// Loads state, persists it immediately (stable `DeviceID`), then syncs: the first join onto the cloud copy,
    /// once the initial key-value sync has been observed. The outcome carries whatever the cloud adds to (or
    /// restores into) the local stores.
    @discardableResult
    public func start(local: SyncSnapshotProvider) async -> SyncEngineOutcome? {
        await acquire()
        defer { release() }
        let load = await stateStore.load()
        state = load.state
        consent = load.consent
        do {
            try await stateStore.save(state)  // before any tick: the DeviceID must be on disk first
            durabilityFailed = false
        } catch {
            durabilityFailed = true
        }
        // Resume above everything this device ever issued OR observed (stamps in the persisted documents).
        let issued = [state.lastStamp, highestStoredStamp()].compactMap { $0 }.max()
        clock = HybridClock(device: state.device, last: issued)
        started = true
        generation += 1
        initialSyncSeen = false
        contactEpoch += 1
        contact.reset(cacheTrusted: true)
        switchAnnounced = false
        announcedID = 0
        consumedID = 0
        pendingFresh = true
        let snapshot = local()
        lastLocal = Self.cleared(snapshot)
        await recordReported(snapshot)
        // A durable announcement (`persistAnnouncedSwitch`) that no pass consumed before the process ended means the
        // account may have been replaced under an unchanged fingerprint: the replacement cache is NOT trusted, and the
        // switch (hold, dropped bases, new epoch) is applied now, before anything can push.
        let access = await checkAccount(force: state.bases[SyncEngineStateKeys.pendingSwitch] != nil)
        return await cycle(local: snapshot, fingerprint: access.fingerprint)
    }

    /// Persists the announcement of an account change (the same durable marker sync-off uses), so a process that ends
    /// before the forced switch ran still starts pull-only against the replaced account. Idempotent; the switch itself
    /// clears it.
    public func persistAnnouncedSwitch(id: Int) async {
        await acquire()
        defer { release() }
        // An announcement a switch already consumed (an in-flight pass was fenced first) must not resurrect the marker.
        guard started, id > consumedID else { return }
        state.bases[SyncEngineStateKeys.pendingSwitch] = Data(String(id).utf8)
        await persist()
    }

    /// Announces, synchronously and BEFORE the engine gate is free, that an `.accountChange` is on its way. Until the
    /// forced switch runs, no push may leave: the write fence refuses, so a pass already queued or in flight cannot
    /// write the old account's documents into a replaced account that has the same fingerprint.
    public func accountChangeAnnounced(id: Int) {
        guard id > consumedID else { return }
        announcedID = max(announcedID, id)
        switchAnnounced = true
    }

    /// Records an unreported local edit durably (documents, baseline, disk) WITHOUT a pass: no cloud call, no push,
    /// and the post-switch hold is NOT lifted. The coordinator uses it for an edit made before an account switch,
    /// so the edit survives a relaunch and only a NEW explicit edit releases the hold.
    @discardableResult
    public func recordLocalEdit(_ local: SyncSnapshotProvider) async -> Bool {
        await acquire()
        defer { release() }
        guard started else { return false }
        let snapshot = local()
        let previous = lastLocal ?? snapshot
        if Self.cleared(snapshot) != Self.cleared(previous) || !snapshot.deletedSources.isEmpty {
            await record(from: previous, to: snapshot)
        }
        lastLocal = Self.cleared(snapshot)
        await persist()
        return true
    }

    /// Reports the local stores' current content. Records the edit (when documents are joined), then pulls,
    /// merges and pushes. An edit lifts the post-account-switch push hold, unless the switch was detected by
    /// this very call.
    @discardableResult
    public func localChanged(_ local: SyncSnapshotProvider) async -> SyncEngineOutcome? {
        await acquire()
        defer { release() }
        guard started else { return SyncEngineOutcome() }
        let snapshot = local()
        let previous = lastLocal ?? snapshot
        let changed = Self.cleared(snapshot) != Self.cleared(previous) || !snapshot.deletedSources.isEmpty
        let access = await checkAccount()
        if changed {
            await record(from: previous, to: snapshot)
            if !access.switched { state.bases[SyncEngineStateKeys.pushHold] = nil }
        }
        lastLocal = Self.cleared(snapshot)
        await persist()
        return await cycle(local: snapshot, fingerprint: access.fingerprint)
    }

    /// Reacts to a key-value notification: merges what arrived, reports what changed locally, and writes back
    /// only when the merge differs from the remote bytes.
    @discardableResult
    public func remoteChanged(
        _ change: KeyValueSyncChange, local: SyncSnapshotProvider, announcement: Int? = nil
    ) async -> SyncEngineOutcome? {
        await acquire()
        defer { release() }
        guard started else { return SyncEngineOutcome() }
        guard consent == .enabled else {
            // Off: no account judgement is possible, but an initial sync is still an observation to remember so
            // re-enabling does not wait for a missed one; and remember that the account moved.
            if change.reason == .initialSync {
                initialSyncSeen = true
                contact.note(.initialSync)
                contact.authorizeAll()
            }
            // Remember that the account moved, unless this announcement was already consumed by a switch (re-enabling
            // would otherwise force the same switch again). A genuinely new announcement received while off survives.
            if change.reason == .accountChange, !(announcement.map { $0 <= consumedID } ?? false) {
                state.bases[SyncEngineStateKeys.pendingSwitch] = Data([1])
            }
            availability = consent == .disabled ? .disabled : .unavailable
            await persist()
            return SyncEngineOutcome()
        }
        if change.reason == .quotaViolation {
            state.problem = .quotaExceeded
            availability = .problem(.quotaExceeded)
            await persist()
            return SyncEngineOutcome()
        }
        let snapshot = local()
        await recordReported(snapshot)
        // Account FIRST: a switch starts a new contact epoch, and only then does this event count as contact,
        // under the (possibly new) account.
        // An announced change is applied once: if a switch (say a fenced in-flight push) already consumed this
        // announcement, the forced switch is NOT repeated (one epoch bump, no second hold or base drop).
        let alreadyConsumed = announcement.map { $0 <= consumedID } ?? false
        let access = await checkAccount(force: change.reason == .accountChange && !alreadyConsumed)
        switch change.reason {
        case .initialSync:
            initialSyncSeen = true
            contact.note(.initialSync)
            contact.authorizeAll()
        case .serverChange:
            contact.note(.signal)
            contact.authorize(keys: change.keys)
        case .accountChange:
            // Apple documents that the local values were replaced with the new account's: a full download.
            contact.note(.signal)
            contact.authorizeAll()
        case .quotaViolation:
            break  // returned above
        }
        return await cycle(local: snapshot, fingerprint: access.fingerprint)
    }

    /// The coordinator's one-shot contact wake: after the bounded wait the store is treated as empty or silent
    /// and the gate opens for THIS epoch (`.settled`), unless something else opened it first. Inert (`nil`) when
    /// not started or when `epoch` is no longer current; a switch detected here starts a new epoch, so the settle
    /// is void and the gate stays closed. Never recorded without an available account.
    @discardableResult
    public func settleContact(
        epoch: Int, local: SyncSnapshotProvider, isCurrent: @escaping @MainActor () -> Bool = { true }
    ) async -> SyncEngineOutcome? {
        await acquire()
        defer { release() }
        // `isCurrent` lets the caller veto a settle whose wake was cancelled or superseded while it was parked or
        // suspended; it is asked again after the account check, right before anything is recorded as settled.
        guard started, epoch == contactEpoch, isCurrent() else { return nil }
        // Ownership is also the LAST thing checked before any write (`push`), and a vetoed settle is rolled back whole.
        let before = contact
        settleRollback = before
        ownership = isCurrent
        defer {
            ownership = nil
            settleRollback = nil
        }
        let snapshot = local()
        await recordReported(snapshot)
        if consent != .enabled { await noteSwitchWhileOff() }
        let access = await checkAccount()
        guard epoch == contactEpoch, isCurrent() else {
            // A switch found HERE starts a new epoch and voids this settle, but its fingerprint, dropped bases and
            // hold must still reach the disk (a restart would otherwise forget the switch).
            if switchUnsaved { await persist() }
            return nil
        }
        if access.fingerprint != nil { contact.settled = true }
        return await cycle(local: snapshot, fingerprint: access.fingerprint)
    }

    /// Re-evaluates consent-independent conditions (account, quota, schema) and syncs now. For foreground
    /// triggers and for recovering from `unavailable`.
    @discardableResult
    public func refresh(local: SyncSnapshotProvider) async -> SyncEngineOutcome? {
        await acquire()
        defer { release() }
        guard started else { return SyncEngineOutcome() }
        let snapshot = local()
        await recordReported(snapshot)
        if consent != .enabled { await noteSwitchWhileOff() }
        let access = await checkAccount()
        return await cycle(local: snapshot, fingerprint: access.fingerprint)
    }

    /// Turns sync on or off. Throws if the consent flag cannot be written (nothing changes then). Turning it on
    /// merges what was stamped while off; turning it off makes no key-value call. An account switch seen while
    /// off installs the push hold when sync turns back on, even if the account looks the same again.
    @discardableResult
    public func setEnabled(_ enabled: Bool, local: SyncSnapshotProvider) async throws -> SyncEngineOutcome? {
        await acquire()
        defer { release() }
        guard started else { return SyncEngineOutcome() }
        state = try await stateStore.setEnabled(enabled, in: state)
        consent = enabled ? .enabled : .disabled
        generation += 1
        guard enabled else {
            availability = .disabled
            return stamped(SyncEngineOutcome())
        }
        let snapshot = local()
        await recordReported(snapshot)
        let access = await checkAccount(force: state.bases[SyncEngineStateKeys.pendingSwitch] != nil)
        return await cycle(local: snapshot, fingerprint: access.fingerprint)
    }

    /// Settles a conflict row. `useOther: false` keeps the winner (the row just goes). `useOther: true` restores
    /// the other side's value stamped FRESH, so it wins on every device. It is an explicit local edit.
    @discardableResult
    public func resolve(_ conflict: SyncConflict, useOther: Bool, local: SyncSnapshotProvider) async -> SyncEngineOutcome? {
        await acquire()
        defer { release() }
        guard started, let row = state.conflicts.first(where: { $0.id == conflict.id }) else { return SyncEngineOutcome() }
        let stashKey = SyncEngineStateKeys.conflictOther(row.id)
        let other = state.bases[stashKey].flatMap { try? SyncCoding.decode(SyncConflictOther.self, from: $0) }
        state.conflicts.removeAll { $0.id == row.id }
        state.bases[stashKey] = nil
        guard useOther, let other, var doc = stored(SyncKeys.sources, SourcesSyncDocument.self),
            let record = doc.records[row.sourceID]
        else {
            await persist()
            return SyncEngineOutcome()
        }
        let access = await checkAccount()
        let stamp = await stamp()
        var source = record.source
        switch row.field {
        case .name: source.name = other.value ?? ""
        case .kind: if let raw = other.value, let kind = SourceKind(rawValue: raw) { source.kind = kind }
        case .xtreamServer: source.xtreamServer = other.value.flatMap(URL.init(string:))
        case .xtreamUsername: source.xtreamUsername = other.value
        }
        let projected = SourceSyncProjection.record(from: source, stamp: stamp)
        doc.records[row.sourceID] = record.adopting(
            projected, name: row.field == .name, kind: row.field == .kind, server: row.field == .xtreamServer,
            username: row.field == .xtreamUsername)
        state.documents[SyncKeys.sources] = try? SyncCoding.encode(doc)  // an explicit local edit: durable now
        if !access.switched { state.bases[SyncEngineStateKeys.pushHold] = nil }
        await persist()
        let held = local()  // what the stores hold before this resolve is applied
        var adjusted = held
        adjusted.sources = doc.sources
        lastLocal = Self.cleared(adjusted)
        passFailed = false
        guard var outcome = await cycle(local: adjusted, fingerprint: access.fingerprint) else { return nil }
        // A failed pass (quota or undurable stamp) delivers NO store payload and no effects: availability and
        // conflicts only. The committed document still holds the resolve; the retry recomputes and delivers it.
        if passFailed {
            pendingFresh = true  // the committed document holds the resolve; the retry reports it against the stores
            return outcome
        }
        // Effects are recomputed from what the stores held to the sources this outcome delivers, so every
        // reported effect is present in the payload (the pass may have changed the source again, or failed and
        // delivered nothing of its own; the committed document holds the resolve either way).
        let delivered = stored(SyncKeys.sources, SourcesSyncDocument.self)?.sources ?? doc.sources
        let effects = contentEffects(from: held.sources, to: delivered)
        outcome.sourceEffects = effects
        outcome.sources = effects.isEmpty ? nil : delivered
        return outcome
    }

    /// Drops a conflict row without touching any data.
    public func dismiss(_ conflict: SyncConflict) async {
        await acquire()
        defer { release() }
        guard started else { return }
        state.conflicts.removeAll { $0.id == conflict.id }
        state.bases[SyncEngineStateKeys.conflictOther(conflict.id)] = nil
        await persist()
    }

    // MARK: Stamps (the only way to obtain one)

    /// Ticks the clock and persists `lastStamp` BEFORE handing the stamp out (write-ahead), once per operation.
    private func stamp() async -> SyncStamp {
        if let opStamp { return opStamp }
        let stamp = clock.tick(now: now())
        state.lastStamp = stamp
        _ = await saveDurable()  // a failure blocks the push (see `cycle`)
        opStamp = stamp
        return stamp
    }

    /// What may be on disk right now. Inside a pass: the committed (pre-pass) state with only `lastStamp`
    /// advanced. Outside a pass: the current state (recorded local edits are durable intents).
    private func durableState() -> SyncLocalState {
        guard var committed = passCommitted else { return state }
        committed.lastStamp = state.lastStamp
        return committed
    }

    /// Saves `durableState()`. Returns whether it is on disk.
    private func saveDurable() async -> Bool {
        do {
            try await stateStore.save(durableState())
            durabilityFailed = false
            if passCommitted == nil { switchUnsaved = false }
            return true
        } catch {
            durabilityFailed = true
            return false
        }
    }

    private func observe(_ stamps: [SyncStamp]) {
        for stamp in stamps { clock.observe(stamp) }
    }

    // MARK: Account and consent

    private struct Access {
        var fingerprint: Data?
        var switched = false
    }

    /// Decides whether the cloud may be touched, and applies an account switch (D4) when one is seen.
    private func checkAccount(force: Bool = false) async -> Access {
        guard consent == .enabled else {
            await noteSwitchWhileOff(force: force)
            availability = consent == .disabled ? .disabled : .unavailable
            return Access(fingerprint: nil)
        }
        switch await account.current() {
        case .unavailable:
            if force { applySwitch(to: nil) }
            availability = .unavailable
            return Access(fingerprint: nil, switched: force)
        case .available(let fingerprint):
            if force || (state.accountFingerprint != nil && state.accountFingerprint != fingerprint) {
                applySwitch(to: fingerprint)
                return Access(fingerprint: fingerprint, switched: true)
            }
            if state.accountFingerprint == nil { state.accountFingerprint = fingerprint }
            return Access(fingerprint: fingerprint)
        }
    }

    /// D4: drop merge bases (and the conflict rows built on them), forget the old account's quota state, and hold
    /// every push until the next explicit local edit, so account A's library is never copied into account B.
    private func applySwitch(to fingerprint: Data?) {
        generation += 1
        initialSyncSeen = false  // the new account's cloud copy has not been read yet
        contactEpoch += 1
        switchAnnounced = false
        consumedID = max(consumedID, announcedID)  // every announcement known now is consumed by this switch
        contact.reset(cacheTrusted: false)  // the cache could predate the system's replacement of the values
        switchUnsaved = true
        state.bases = [:]
        state.conflicts = []
        state.problem = nil
        state.bases[SyncEngineStateKeys.pushHold] = Data([1])
        state.accountFingerprint = fingerprint
    }

    /// Remembers (in state, so it survives a restart) that the account changed while sync was off.
    private func noteSwitchWhileOff(force: Bool = false) async {
        var moved = force
        if case .available(let fingerprint) = await account.current(), let stored = state.accountFingerprint, stored != fingerprint {
            moved = true
        }
        if moved { state.bases[SyncEngineStateKeys.pendingSwitch] = Data([1]) }
    }

    /// Deletions made before the first join (no document existed to tombstone them in), with the stamp of the
    /// delete. Persisted in `bases` (dropped by an account switch, which also discards the pre-join intent).
    private var pendingDeletes: [SourceID: SyncStamp] {
        get {
            // An intent captured under another account is never replayed into this one.
            if let owner = state.bases[SyncEngineStateKeys.pendingDeletesAccount], owner != state.accountFingerprint {
                return [:]
            }
            guard let data = state.bases[SyncEngineStateKeys.pendingDeletes],
                let list = try? SyncCoding.decode([Tombstone<SourceID>].self, from: data)
            else { return [:] }
            return Dictionary(list.map { ($0.id, $0.stamp) }, uniquingKeysWith: max)
        }
        set {
            state.bases[SyncEngineStateKeys.pendingDeletesAccount] = newValue.isEmpty ? nil : state.accountFingerprint
            state.bases[SyncEngineStateKeys.pendingDeletes] = newValue.isEmpty
                ? nil
                : try? SyncCoding.encode(newValue.map { Tombstone(id: $0.key, stamp: $0.value) }.sorted { $0.id.rawValue.uuidString < $1.id.rawValue.uuidString })
        }
    }

    private func highestStoredStamp() -> SyncStamp? {
        var all: [SyncStamp] = []
        if let doc = stored(SyncKeys.preferences, PreferencesSyncDocument.self) { all += SyncStampScan.stamps(in: doc) }
        if let doc = stored(SyncKeys.sources, SourcesSyncDocument.self) { all += SyncStampScan.stamps(in: doc) }
        if let doc = stored(SyncKeys.overrides, OverridesSyncDocument.self) { all += SyncStampScan.stamps(in: doc) }
        return all.max()
    }

    private func stamped(_ outcome: SyncEngineOutcome) -> SyncEngineOutcome {
        var out = outcome
        out.generation = generation
        return out
    }

    // MARK: Recording local edits

    private func record(from previous: SyncSnapshot, to snapshot: SyncSnapshot) async {
        let stamp = await stamp()
        if let doc = stored(SyncKeys.preferences, PreferencesSyncDocument.self) {
            let updated = doc.recording(from: previous.preferences, to: snapshot.preferences, stamp: stamp)
            state.documents[SyncKeys.preferences] = try? SyncCoding.encode(updated)
        }
        let currentIDs = Set(snapshot.sources.map(\.id))
        let removed = Set(previous.sources.map(\.id)).subtracting(currentIDs)
            .union(snapshot.deletedSources.subtracting(currentIDs))
        if stored(SyncKeys.sources, SourcesSyncDocument.self) == nil, !removed.isEmpty {
            // Not joined yet (the initial sync is pending): remember the deletions so the first join honors them.
            var pending = pendingDeletes
            for id in removed where pending[id] == nil { pending[id] = stamp }
            pendingDeletes = pending
        }
        if var doc = stored(SyncKeys.sources, SourcesSyncDocument.self) {
            doc = doc.recording(from: previous.sources, to: snapshot.sources, stamp: stamp)
            for id in snapshot.deletedSources.subtracting(currentIDs) {
                guard let record = doc.records[id] else { continue }
                let effective = max(doc.tombstones[id] ?? stamp, stamp)
                guard effective > record.latestStamp else { continue }
                doc.records[id] = nil
                doc.tombstones[id] = effective
            }
            state.documents[SyncKeys.sources] = try? SyncCoding.encode(doc)
        }
        if var doc = stored(SyncKeys.overrides, OverridesSyncDocument.self) {
            // Pins of a deleted source are NOT removed here: only a pass that sees the merged sources document
            // actually delete the source may tombstone them (a delete can lose, or the domain can be read-only).
            doc = doc.recording(from: previous.overrides, to: snapshot.overrides, stamp: stamp)
            state.documents[SyncKeys.overrides] = try? SyncCoding.encode(doc)
        }
    }

    /// Deletions reported through `deletedSources` on an entry point other than `localChanged` are recorded as
    /// durable intents BEFORE the pass (queued when not joined yet), so a one-shot report survives a failed pass.
    private func recordReported(_ snapshot: SyncSnapshot) async {
        guard !snapshot.deletedSources.isEmpty else { return }
        await record(from: Self.cleared(snapshot), to: snapshot)
        await persist()
    }

    /// Pin hygiene: the overrides document cannot see source tombstones, so a deleted source's pins are removed
    /// explicitly (strictly newer than the pins, because the clock has observed them).
    private static func removePins(of sources: Set<SourceID>, from doc: inout OverridesSyncDocument, at stamp: SyncStamp) {
        guard !sources.isEmpty else { return }
        for key in doc.pins.live.keys where sources.contains(key.sourceID) { doc.pins.remove(key, at: stamp) }
    }

    // MARK: The sync pass

    private struct RemoteRead<Doc: Codable & Sendable> {
        var body: Doc?
        var newer = false
    }

    private struct PendingWrite {
        var key: String
        var envelope: Data
    }

    private func readRemote<Doc: Codable & Sendable>(_ key: String, _ type: Doc.Type) -> RemoteRead<Doc> {
        guard let data = kvs.data(forKey: key) else { return RemoteRead() }
        switch SyncEnvelope<Doc>.read(data) {
        case .readable(let envelope): return RemoteRead(body: envelope.body)
        case .newerSchema: return RemoteRead(newer: true)
        case .malformed: return RemoteRead()  // unreadable bytes are treated as empty and overwritten
        }
    }

    private func stored<Doc: Decodable>(_ key: String, _ type: Doc.Type) -> Doc? {
        state.documents[key].flatMap { try? SyncCoding.decode(type, from: $0) }
    }

    /// One pass: read all three keys, merge, compute what changed locally, then write what differs.
    /// `fresh` (app start) reports changes against the LOCAL SNAPSHOT instead of the stored documents, so a
    /// purged local store gets everything restored (never deleted, never tombstoned).
    private func cycle(local: SyncSnapshot, fingerprint: Data?) async -> SyncEngineOutcome? {
        guard let fingerprint else {
            await persist()
            return stamped(SyncEngineOutcome())
        }
        // Startup gate: until the engine is in cloud contact (see `SyncContactGate`; reset on every start and
        // account change) the cloud copy is unknown, so neither seeding nor pushing may happen.
        let cachedKeys = Set(SyncKeys.all.filter { kvs.data(forKey: $0) != nil })
        guard contact.evaluate(cacheHasContent: !cachedKeys.isEmpty) != nil else {
            availability = .syncing
            if switchUnsaved { await persist() }  // a restart must restore the new fingerprint, dropped bases and hold
            return stamped(SyncEngineOutcome())
        }
        /// A key with no stored document and no readable body is touched only when authorized (per-key bound).
        func mayJoin(_ key: String, stored: Bool, remoteReadable: Bool) -> Bool {
            stored || remoteReadable || contact.mayWrite(key: key, cached: cachedKeys.contains(key))
        }
        let epoch = generation
        let documentsBefore = state.documents  // restored if the account moves mid-pass
        passCommitted = state  // the committed (pre-pass) state: the only documents/bases any in-pass save writes
        let fresh = pendingFresh
        pendingFresh = false
        availability = .syncing
        let current = now()
        let tombstoneCutoff = current.addingTimeInterval(-SyncBudget.tombstoneRetention)
        let exclusionCutoff = current.addingTimeInterval(-OverridesSyncDocument.exclusionRetention)
        var outcome = SyncEngineOutcome()
        var newerSchema = false
        var quota = false

        // Read everything first, so the clock has seen every stamp before it issues one.
        let remoteSources = readRemote(SyncKeys.sources, SourcesSyncDocument.self)
        let remotePrefs = readRemote(SyncKeys.preferences, PreferencesSyncDocument.self)
        let remoteOverrides = readRemote(SyncKeys.overrides, OverridesSyncDocument.self)
        newerSchema = remoteSources.newer || remotePrefs.newer || remoteOverrides.newer
        if let body = remoteSources.body { observe(SyncStampScan.stamps(in: body)) }
        if let body = remotePrefs.body { observe(SyncStampScan.stamps(in: body)) }
        if let body = remoteOverrides.body { observe(SyncStampScan.stamps(in: body)) }
        opStamp = nil  // stamps issued from here on come after everything observed above
        let dummy = SyncStamp(millis: 0, counter: 0, device: state.device)

        // Sources
        let storedSources = stored(SyncKeys.sources, SourcesSyncDocument.self)
        let seededSources = SourcesSyncDocument.seeded(from: local.sources, stamp: dummy)
        let beforeSources = (fresh || storedSources == nil) ? seededSources : storedSources!
        var mergedSources = storedSources
        var effects = SourceSyncEffects()
        var sourcesBaseAdvances = true
        if !remoteSources.newer,
            mayJoin(SyncKeys.sources, stored: storedSources != nil, remoteReadable: remoteSources.body != nil)
        {
            var merged: SourcesSyncDocument
            var found: [SyncConflict] = []
            if let localDoc = storedSources {
                if let remote = remoteSources.body {
                    let base = state.bases[SyncKeys.sources].flatMap { try? SyncCoding.decode(SourcesSyncDocument.self, from: $0) }
                    let result = SourcesSyncMerge.merge(local: localDoc, remote: remote, base: base, now: current)
                    merged = result.merged
                    found = result.conflicts
                    // Known gap (accepted, pinned by tests): two edits that never observe each other (neither
                    // read the other's pushed bytes) converge by deterministic newer-stamp-wins with NO row, because
                    // the receiver's base already equals its own pushed state. Closing it needs base-carrying
                    // documents (a causal context inside the wire format), which is out of scope for Task 6.
                    // The base is the last document known to be shared: it advances when news arrived or the
                    // cloud already equals the merge, never on a bare local-ahead push (that would hide a
                    // concurrent edit from conflict detection).
                    let remoteBytes = try? SyncCoding.encode(remote)
                    let localBytes = try? SyncCoding.encode(localDoc)
                    let mergedBytes = try? SyncCoding.encode(result.merged)
                    sourcesBaseAdvances = mergedBytes != localBytes  // the cloud brought news
                        || mergedBytes == remoteBytes  // the cloud already holds everything we have
                        || state.bases[SyncKeys.sources] == nil
                } else {
                    merged = localDoc
                }
                if fresh || !found.isEmpty || remoteSources.body != nil {
                    effects = SourcesSyncMerge.effects(local: beforeSources, merged: merged)
                }
            } else {
                let stamp = await stamp()
                // Deletions made before this first join (pending ones, plus any reported right now) are seeded as
                // tombstones BEFORE the cloud is unioned in, so the join cannot restore what the user deleted.
                var deleted = pendingDeletes
                for id in local.deletedSources where deleted[id] == nil { deleted[id] = stamp }
                var cloud = remoteSources.body ?? SourcesSyncDocument.seeded(from: [], stamp: dummy)
                for (id, at) in deleted {
                    if let record = cloud.records[id] {
                        let effective = max(cloud.tombstones[id] ?? at, at)
                        guard effective > record.latestStamp else { continue }  // a newer remote edit still wins
                        cloud.records[id] = nil
                        cloud.tombstones[id] = effective
                    } else {
                        // No cloud record (no key, or a key that never had it): the explicit deletion is still
                        // recorded, so a source that shows up later cannot undo it.
                        cloud.tombstones[id] = max(cloud.tombstones[id] ?? at, at)
                    }
                }
                let kept = local.sources.filter { deleted[$0.id] == nil }
                if remoteSources.body == nil {
                    // A key with no known content: a zero-stamp seed is pure filler (it fills only what nobody has
                    // written); the pre-join deletions keep their REAL stamps as tombstones over it.
                    merged = SourcesSyncDocument.seeded(from: kept, stamp: dummy)
                    merged.tombstones = cloud.tombstones
                } else {
                    merged = cloud.joining(kept, stamp: stamp)
                }
                effects = SourcesSyncMerge.effects(local: beforeSources, merged: merged)
            }
            merged.pruneTombstones(olderThan: tombstoneCutoff)
            record(conflicts: found, local: storedSources, remote: remoteSources.body, merged: merged)
            mergedSources = merged
        }
        if let mergedSources {
            let liveIDs = Set(mergedSources.sources.map(\.id))
            for row in state.conflicts where !liveIDs.contains(row.sourceID) {
                state.bases[SyncEngineStateKeys.conflictOther(row.id)] = nil
            }
            state.conflicts.removeAll { !liveIDs.contains($0.sourceID) }
        }
        outcome.sourceEffects = effects
        if !effects.isEmpty, let mergedSources { outcome.sources = mergedSources.sources }
        outcome.newConflicts = newConflictRows

        // Preferences
        let storedPrefs = stored(SyncKeys.preferences, PreferencesSyncDocument.self)
        let seededPrefs = PreferencesSyncDocument.seeded(from: local.preferences, stamp: dummy)
        let beforePrefs = (fresh || storedPrefs == nil) ? seededPrefs : storedPrefs!
        var mergedPrefs = storedPrefs
        if !remotePrefs.newer,
            mayJoin(SyncKeys.preferences, stored: storedPrefs != nil, remoteReadable: remotePrefs.body != nil)
        {
            var merged: PreferencesSyncDocument
            if let localDoc = storedPrefs {
                merged = remotePrefs.body.map { localDoc.merged(with: $0) } ?? localDoc
            } else {
                let stamp = await stamp()
                merged = remotePrefs.body?.joining(local.preferences, stamp: stamp)
                    ?? PreferencesSyncDocument.seeded(from: local.preferences, stamp: dummy)
            }
            merged.favorites.pruneTombstones(olderThan: tombstoneCutoff)
            merged.hiddenLeagues.pruneTombstones(olderThan: tombstoneCutoff)
            mergedPrefs = merged
            if merged.preferences != beforePrefs.preferences { outcome.preferences = merged.preferences }
        }

        // Overrides
        let storedOverrides = stored(SyncKeys.overrides, OverridesSyncDocument.self)
        let seededOverrides = OverridesSyncDocument.seeded(from: local.overrides, stamp: dummy)
        let beforeOverrides = (fresh || storedOverrides == nil) ? seededOverrides : storedOverrides!
        var mergedOverrides = storedOverrides
        let liveBefore = Set(beforeSources.sources.map(\.id))
        let liveAfter = mergedSources.map { Set($0.sources.map(\.id)) } ?? liveBefore
        // Sources the merged document actually deletes: a tombstone is present AND winning (no live record). A
        // newer-schema (unmergeable) sources domain is fully read-only: it deletes nothing and changes no pins.
        let sourcesMergeable = !remoteSources.newer
        let deletedByMerge: Set<SourceID> = sourcesMergeable
            ? mergedSources.map { Set($0.tombstones.keys).subtracting($0.sources.map(\.id)) } ?? [] : []
        if !remoteOverrides.newer,
            mayJoin(SyncKeys.overrides, stored: storedOverrides != nil, remoteReadable: remoteOverrides.body != nil)
        {
            var merged: OverridesSyncDocument
            if let localDoc = storedOverrides {
                merged = remoteOverrides.body.map { OverridesSyncMerge.merge(local: localDoc, remote: $0, now: current) }
                    ?? localDoc.pruningExclusions(before: exclusionCutoff)
            } else {
                let stamp = await stamp()
                // Only a deletion the merge actually carried out counts: a queued delete that lost to a newer
                // cloud edit leaves the source live, and its pins (the cloud's newer ones included) must survive.
                let deleted = Set(pendingDeletes.keys).union(local.deletedSources).intersection(deletedByMerge)
                var ownPins = local.overrides
                ownPins.pins.removeAll { deleted.contains($0.sourceID) }  // never re-offer a deleted source's pin
                merged = (remoteOverrides.body?.joining(ownPins, stamp: stamp)
                    ?? OverridesSyncDocument.seeded(from: ownPins, stamp: dummy))
                    .pruningExclusions(before: exclusionCutoff)
                // Their pins are tombstoned too, whether or not the cloud has them, so a pin that reaches the
                // cloud later from an older view cannot revive them.
                for pin in local.overrides.pins where deleted.contains(pin.sourceID) {
                    if let key = try? PinKey(networkKey: pin.networkKey, sourceID: pin.sourceID) { merged.pins.remove(key, at: stamp) }
                }
            }
            // Pins of every source the merged document deletes (remote or local deletion alike), and only those.
            let gone = deletedByMerge
            if merged.pins.live.keys.contains(where: { gone.contains($0.sourceID) }) {
                let stamp = await stamp()
                Self.removePins(of: gone, from: &merged, at: stamp)
            }
            merged.pruneTombstones(olderThan: tombstoneCutoff)
            mergedOverrides = merged
            // A newer-schema Sources domain is unmergeable: no liveness filtering at all (verbatim pins).
            let before = beforeOverrides.overrides(
                liveSources: sourcesMergeable ? liveBefore : nil, pruneBefore: exclusionCutoff)
            let after = merged.overrides(
                liveSources: sourcesMergeable ? liveAfter : nil, pruneBefore: exclusionCutoff)
            // Also strip pins the caller still holds for a source that is gone (a local delete leaves them behind).
            let orphaned = sourcesMergeable && local.overrides.pins.contains { !liveAfter.contains($0.sourceID) }
            if after != before || orphaned { outcome.overrides = after }
        }

        // Persist documents and bases; plan the writes.
        var pending: [PendingWrite] = []
        var sourcesBody: Data?
        func plan<Doc: Codable & Sendable>(_ key: String, _ merged: Doc?, _ remote: RemoteRead<Doc>) {
            guard let merged, !remote.newer, let body = try? SyncCoding.encode(merged) else { return }
            state.documents[key] = body
            if key == SyncKeys.sources {
                sourcesBody = body
                if sourcesBaseAdvances { state.bases[key] = body }
            }
            let remoteBody = remote.body.flatMap { try? SyncCoding.encode($0) }
            guard body != remoteBody,
                let envelope = try? SyncCoding.encode(SyncEnvelope(writer: state.device, body: merged))
            else { return }
            pending.append(PendingWrite(key: key, envelope: envelope))
        }
        plan(SyncKeys.preferences, mergedPrefs, remotePrefs)
        plan(SyncKeys.sources, mergedSources, remoteSources)
        plan(SyncKeys.overrides, mergedOverrides, remoteOverrides)

        var blocked = false
        var fenced = false
        var vetoed = false
        if !pending.isEmpty, !isPushHeld {
            // Split persistence, save 1 (pre-push): the advanced `lastStamp` with the PRE-PASS documents and bases
            // only. If it fails, nothing is pushed (an undurable stamp must not leave the device).
            if !(await saveDurable()) {
                blocked = true
            } else {
                switch await push(pending, fingerprint: fingerprint) {
                case .written:
                    // Our own pushed values are shared basis: the cloud now holds exactly what we have.
                    if pending.contains(where: { $0.key == SyncKeys.sources }), let sourcesBody {
                        state.bases[SyncKeys.sources] = sourcesBody
                    }
                case .quota: quota = true
                case .vetoed: vetoed = true
                case .fenced:
                    // The account moved under us: finish the switch (pull-only, bases dropped) instead of
                    // pretending the pass succeeded.
                    fenced = true
                    if case .available(let now) = await account.current() { applySwitch(to: now) } else { applySwitch(to: nil) }
                }
            }
        }

        if (quota || blocked || vetoed) && !fenced, let committed = passCommitted {
            // A failed push: the pass's working state is never adopted, in memory or on disk (save 2 only follows
            // a successful push). The committed state stays what it was before the pass, plus the advanced
            // `lastStamp` (already durable through save 1, or never pushed). The outcome carries NO store payload
            // and no conflict rows: the local stores keep matching the committed documents, and the retry
            // recomputes everything from the then-current snapshot (and reports rows on the first pass that
            // succeeds).
            let issued = state.lastStamp
            state = committed
            state.lastStamp = issued
            state.problem = newerSchema ? .newerSchema : (quota ? .quotaExceeded : committed.problem)
            availability = blocked ? .unavailable : (vetoed ? .syncing : .problem(state.problem ?? .quotaExceeded))
            if vetoed, let rollback = settleRollback { contact = rollback }  // the settle never happened
            pendingFresh = fresh  // a start-relative report is still owed
            passFailed = true
            passCommitted = nil
            lastLocal = Self.cleared(local)
            await persist()
            return stamped(SyncEngineOutcome())
        }
        passCommitted = nil

        // Pre-join deletions are forgotten only once their tombstones are in the cloud (or the cloud already has
        // them): never while a push is held, blocked, rejected or fenced.
        let tombstonesLanded = pending.isEmpty || (!blocked && !fenced && !quota && !isPushHeld)
        if state.documents[SyncKeys.sources] != nil, state.documents[SyncKeys.overrides] != nil, tombstonesLanded {
            pendingDeletes = [:]
        }
        state.problem = newerSchema ? .newerSchema : (quota ? .quotaExceeded : nil)
        if fenced {
            if case .unavailable = await account.current() { availability = .unavailable } else { availability = .syncing }
        } else if blocked {
            availability = .unavailable
        } else {
            state.lastSyncedAt = current
            availability = state.problem.map { .problem($0) } ?? .upToDate(current)
        }
        if generation != epoch {
            // The account moved during the pass: nothing it computed may reach the caller under the new epoch.
            // Report against the snapshot on the next pass instead (nothing was applied).
            // Documents revert too: what was merged came from the OLD account and must never be replayed as news
            // under the new one (the new bases, fingerprint and hold stay as `applySwitch` set them).
            state.documents = documentsBefore
            pendingFresh = true
            lastLocal = Self.cleared(local)
            await persist()
            return nil
        }
        outcome.generation = epoch
        var adjusted = local
        if let preferences = outcome.preferences { adjusted.preferences = preferences }
        if let sources = outcome.sources { adjusted.sources = sources }
        if let overrides = outcome.overrides { adjusted.overrides = overrides }
        lastLocal = Self.cleared(adjusted)
        await persist()
        return outcome
    }

    private enum PushResult { case written, quota, fenced, vetoed }

    /// Writes the planned keys unless a budget or the account fence says no. A rejected write leaves that key's
    /// bytes as they were; keys already written by this batch are put back (best effort), so the batch is never
    /// half-applied, and the caller reports quota.
    private func push(_ pending: [PendingWrite], fingerprint: Data) async -> PushResult {
        let planned = Dictionary(uniqueKeysWithValues: pending.map { ($0.key, $0.envelope) })
        let sizes = SyncKeys.all.map { planned[$0]?.count ?? kvs.data(forKey: $0)?.count ?? 0 }
        guard SyncBudget.fits(perKey: sizes) else { return .quota }
        beforePushForTesting?()
        // Fence: a write queued for the old account must never reach the new one. An announced account change fences
        // even when the fingerprint did not move (a same-fingerprint replacement, or empty tvOS fingerprints).
        guard !switchAnnounced, await account.current() == .available(fingerprint: fingerprint), !switchAnnounced
        else { return .fenced }
        // The wake that asked for this settle must still own it at the very last point before the first write.
        guard ownership?() ?? true else { return .vetoed }
        var written: [(key: String, prior: Data?)] = []
        for write in pending {
            let prior = kvs.data(forKey: write.key)
            kvs.set(write.envelope, forKey: write.key)
            guard kvs.data(forKey: write.key) == write.envelope else {
                for entry in written.reversed() { kvs.set(entry.prior, forKey: entry.key) }
                return .quota
            }
            written.append((write.key, prior))
        }
        kvs.synchronize()
        return .written
    }

    // MARK: Conflict rows

    private var newConflictRows: [SyncConflict] = []

    /// Stores rows that are new or whose values changed (a repeat of the same row is not raised again) and
    /// stashes the loser's raw value for "use the other".
    private func record(
        conflicts found: [SyncConflict], local: SourcesSyncDocument?, remote: SourcesSyncDocument?,
        merged: SourcesSyncDocument
    ) {
        newConflictRows = []
        for conflict in found {
            if let existing = state.conflicts.first(where: { $0.id == conflict.id }),
                existing.kept == conflict.kept, existing.other == conflict.other
            { continue }
            // At most one open row per (source, field): update in place, never append a second.
            if let index = state.conflicts.firstIndex(where: { $0.id == conflict.id }) {
                state.conflicts[index] = conflict
            } else {
                state.conflicts.append(conflict)
            }
            newConflictRows.append(conflict)
            if let l = local?.records[conflict.sourceID], let r = remote?.records[conflict.sourceID],
                let m = merged.records[conflict.sourceID]
            {
                let lv = Self.raw(conflict.field, l), mv = Self.raw(conflict.field, m), rv = Self.raw(conflict.field, r)
                let other = SyncConflictOther(value: lv == mv ? rv : lv)
                state.bases[SyncEngineStateKeys.conflictOther(conflict.id)] = try? SyncCoding.encode(other)
            }
        }
    }

    private static func raw(_ field: SyncConflictField, _ record: SourceSyncRecord) -> String? {
        switch field {
        case .name: record.name.value
        case .kind: record.kind.value.rawValue
        case .xtreamServer: record.xtreamServer.value?.absoluteString
        case .xtreamUsername: record.xtreamUsername.value
        }
    }

    // MARK: Helpers

    private func persist() async {
        do {
            try await stateStore.save(state)
            durabilityFailed = false
            switchUnsaved = false
        } catch {
            durabilityFailed = true
        }
    }

    private static func cleared(_ snapshot: SyncSnapshot) -> SyncSnapshot {
        var copy = snapshot
        copy.deletedSources = []
        return copy
    }

    /// Effects between two source lists by content alone (stamps play no part).
    private func contentEffects(from before: [Source], to after: [Source]) -> SourceSyncEffects {
        let stamp = SyncStamp(millis: 0, counter: 0, device: state.device)
        return SourcesSyncMerge.effects(
            local: SourcesSyncDocument.seeded(from: before, stamp: stamp),
            merged: SourcesSyncDocument.seeded(from: after, stamp: stamp))
    }

    private func acquire() async {
        if locked {
            await withCheckedContinuation {
                waiters.append($0)
                gateParkedForTesting?()
            }
        } else {
            locked = true
        }
        opStamp = nil
        newConflictRows = []
        if let hook = gateAcquiredForTesting { await hook() }
    }

    private func release() {
        gateReleasedForTesting?()
        if waiters.isEmpty { locked = false } else { waiters.removeFirst().resume() }
    }
}
