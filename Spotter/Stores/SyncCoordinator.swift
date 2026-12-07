import CloudSync
import Foundation
import Observation
import SpotterModels
import Storage
import SwiftUI

/// Wires the sync engine, the key-value seam, the secrets service and the three stores into one object, identically
/// on iOS and tvOS (shared through the `SpotterTV` exception set; platform-neutral).
///
/// ## Startup (the app calls it in this order)
/// `preferences.load()`, `matches.load()` and `sources.start()` (all three), THEN `start()`. `start()` waits for
/// the sources store to have loaded, reads `sources.loadOrigin` AFTER that, and:
/// 1. reads consent (the Keychain flag), sets the Keychain policy to match and runs the one-time Keychain
///    migration when enabled;
/// 2. installs the three `onLocalChange` hooks and starts the engine (which saves its state at once, so the
///    `DeviceID` is stable before any tick) and applies its outcome;
/// 3. installs the credential gate on the sources store, starts listening to key-value and secrets changes,
///    asks the system to synchronize, and, for the fake/demo path only, synthesizes the `.initialSync` the real
///    adapter delivers by itself (also for an EMPTY account);
/// 4. runs one secrets cycle (pull, flush, upload sweep, credential retry).
///
/// ## Local edits and the engine
/// Edits are debounced (1 s, latest wins) and flushed at once on `.background`. Every engine call and the
/// application of its outcome form one critical section (`SyncSerialGate`). An outcome is applied only if its
/// `generation` still equals the engine's; a `nil` outcome (stale, or the cloud was not touchable) is retried on
/// the NEXT trigger and never applied. The three stores are applied through their `applySynced` hooks, which never
/// echo back. A synced source list is delivered through `deliverPending()` and is RE-DELIVERED on every trigger
/// until it lands (nothing local drains a retained job in the idle case); local snapshots are never published
/// while an apply failed, and the snapshot the engine sees always carries the not-yet-landed part of the last
/// outcome (`effectiveSources()`), so a source the engine believes was added can never read as a local deletion.
///
/// ## Secrets
/// The credential gate (`SourceCredentialGating`, see `SyncCoordinator+Gate.swift`) and the secrets cycle (see
/// `SyncCoordinator+Secrets.swift`) are the only paths that touch credentials. There are no direct secret writes
/// here: local commits go through `SecretSyncService.commitValidated`, arrivals through `receive`.
///
/// ## Consent and policy
/// `setEnabled` flips the effective consent and the Keychain policy together (see `SyncConsentBox`).
///
/// The demo and unit-test host use `SyncCoordinator.disabled(...)`: an in-memory cloud, never the real adapter.
@MainActor @Observable
final class SyncCoordinator: SourceCredentialGating {
    // MARK: Published state

    private(set) var availability: SyncAvailability = .disabled
    /// Open conflict rows (connection fields only, D5). Never an alert.
    private(set) var conflicts: [SyncConflict] = []
    private(set) var isEnabled = false
    /// Local sources whose credentials have not arrived or do not belong to their connection ("needs login").
    /// Never an error; retried on `.active` and on every remote change.
    private(set) var awaitingCredentials: Set<SourceID> = []
    /// `sources.json` was missing at start (first launch or an OS purge): the cloud copy restored the list.
    private(set) var restoredFromCloud = false

    // MARK: Collaborators

    @ObservationIgnored let isInert: Bool
    @ObservationIgnored let engine: SyncEngine
    @ObservationIgnored let store: any KeyValueSyncStoring
    @ObservationIgnored let stateStore: SyncLocalStateStore
    @ObservationIgnored let transport: any SecretsTransport
    @ObservationIgnored let service: SecretSyncService
    @ObservationIgnored let preferences: PreferencesStore
    @ObservationIgnored let sources: SourcesStore
    @ObservationIgnored let matches: MatchStore
    @ObservationIgnored let loadSecrets: @Sendable (SourceID) async throws -> SourceSecrets?
    @ObservationIgnored let applyPolicy: @Sendable (KeychainSyncPolicy) async -> Void
    @ObservationIgnored let migrateKeychain: (@Sendable () async throws -> KeychainMigrationReport)?
    @ObservationIgnored let synthesizesInitialSync: Bool
    @ObservationIgnored let debounce: Duration
    @ObservationIgnored let sleep: @Sendable (Duration) async throws -> Void
    /// The bounded wait before the contact wake settles an epoch that nothing else opened, and its sleeper
    /// (separate from the debounce `sleep`).
    @ObservationIgnored let contactWait: Duration
    @ObservationIgnored let contactSleep: @Sendable (Duration) async throws -> Void
    @ObservationIgnored let now: @Sendable () -> Date
    @ObservationIgnored let consent = SyncConsentBox()
    @ObservationIgnored let issuer: SyncStampIssuer
    @ObservationIgnored let secretFile: SyncSecretStateFile
    @ObservationIgnored let gate = SyncSerialGate()
    @ObservationIgnored let outboundFence: SyncOutboundFence

    // MARK: Internals (shared with the extensions)

    @ObservationIgnored var started = false
    @ObservationIgnored var ready = false
    @ObservationIgnored var deviceID: DeviceID?
    @ObservationIgnored var dirty = false
    @ObservationIgnored var needsRetry = false
    @ObservationIgnored var pendingDeleted: Set<SourceID> = []
    @ObservationIgnored var lastProvidedDeleted: Set<SourceID> = []
    @ObservationIgnored var pendingApply: PendingApply?
    /// Bumped by every local edit (`onLocalChange`); compared with `providedGeneration` before an outcome is applied.
    @ObservationIgnored var localGeneration = 0
    /// `localGeneration` at the moment the engine read the local snapshot, and that snapshot.
    @ObservationIgnored var providedGeneration = 0
    @ObservationIgnored var passBase: SyncSnapshot?
    /// Test seam: runs right after the engine read the snapshot (an edit made here lands "mid-pass").
    @ObservationIgnored var afterSnapshotForTesting: (@MainActor () -> Void)?
    /// TEST-ONLY seams (nil in production, so awaiting them never suspends): `beforeApplyForTesting` runs when an
    /// outcome is about to be applied (an edit made here lands "mid-pass", after the engine read its snapshot);
    /// `beforeWriteForTesting` runs between computing what to write and writing it (the apply's own await window).
    @ObservationIgnored var beforeApplyForTesting: (@MainActor (SyncEngineOutcome) async -> Void)?
    /// TEST-ONLY: runs right after the engine's first pass returned, before it is applied (an account change here makes the
    /// outcome stale, the same abort an account change at the push fence causes).
    @ObservationIgnored var afterEngineStartForTesting: (@MainActor () async -> Void)?
    @ObservationIgnored var beforeWriteForTesting: (@MainActor () async -> Void)?
    /// Remote changes that arrived while a synced list had not landed; replayed once it does.
    @ObservationIgnored var deferredChanges: [KeyValueSyncChange] = []
    @ObservationIgnored var debounceTask: Task<Void, Never>?
    /// The one live contact wake of the current epoch, and the token that lets a finishing wake clear only itself.
    @ObservationIgnored var contactWakeTask: Task<Void, Never>?
    @ObservationIgnored var contactWakeToken = UUID()
    @ObservationIgnored var contactWakeEpoch = -1
    /// An `.accountChange` the engine has not seen yet. `handleRemote` sets it BEFORE waiting for the serial gate
    /// (and announces it to the engine), and a blocked delivery keeps it parked. It outranks every write-capable
    /// engine call: nothing may reach the engine's `localChanged` before the forced switch ran.
    @ObservationIgnored var pendingSwitch: PendingSwitch?
    @ObservationIgnored var switchSequence = 0
    /// False until the coordinator's first reconciliation (the first `apply` of `startLocked`) has run: until then the
    /// gate answers nothing, because the binding file may be stale or lost and the pairs not yet reconciled with the
    /// synced document. Waiters resume when it becomes true.
    @ObservationIgnored var verdictReady = false
    /// True once `startLocked` has passed its first reconciliation attempt, successful or not; waiters never park after it.
    @ObservationIgnored var startSettled = false
    /// True while the consent flag exists but cannot be read (`SyncConsent.held`): UNKNOWN consent, which is never the same as an
    /// explicit OFF. Only an explicit off lets the gate answer without a reconciliation.
    @ObservationIgnored var consentHeld = false
    /// True once startup has READ the consent flag (the first thing `startLocked` does). Before it, `isEnabled` and `consentHeld`
    /// are only initial values, and an outcome from a pass that ran earlier (a background flush while the stores were still
    /// loading reaches the not-yet-started engine, which answers with an empty generation-0 outcome) must not establish or
    /// release anything: no verdict exists before startup has read consent and completed the first pass.
    @ObservationIgnored var consentRead = false
    @ObservationIgnored var verdictWaiters: [UUID: CheckedContinuation<Void, Never>] = [:]
    /// True until the pass that CREATES this install's first synced sources document has been reconciled. Only that
    /// pass can bind a source whose credentials predate sync: its pair is born from the local snapshot, so the stored
    /// credentials and the pair describe the same connection. Once a sources document exists (loaded from disk at start,
    /// or created by a pass) a missing or lost pair carries no such evidence, whatever the local metadata says now:
    /// the app may have exited after the store persisted a peer's new connection and before the binding file was saved.
    @ObservationIgnored var firstJoinOpen = false

    /// One announced `.accountChange`. Each announcement is consumed exactly once, by whichever operation reaches the
    /// engine first; the id keeps a newer announcement from being cleared by an older pass.
    struct PendingSwitch {
        let change: KeyValueSyncChange
        let id: Int
    }
    /// Test seam: while set, `deliverPending` reports the synced list as not landed (a blocked delivery).
    @ObservationIgnored var failDeliveryForTesting = false
    /// Test seam: awaited at the start of every write-ahead intent save (park it to hold the save "in flight").
    @ObservationIgnored var stageIntentGateForTesting: (@MainActor () async -> Void)?
    @ObservationIgnored var listenTasks: [Task<Void, Never>] = []
    @ObservationIgnored var refreshTasks: [Task<Void, Never>] = []
    @ObservationIgnored var persistSequence = 0
    @ObservationIgnored var placeholderCounter: UInt32 = UInt32(truncatingIfNeeded: Int(Date().timeIntervalSince1970))
    @ObservationIgnored var secretsCycleRunning = false
    @ObservationIgnored var secretsCycleRerun = false
    @ObservationIgnored private var keychainMigrationDone = false
    /// Redacted outcomes of the last secrets-transport calls (diagnostics only; recording never changes behavior).
    @ObservationIgnored var lastFetchReport: SyncCloudCallReport?
    @ObservationIgnored var lastSubscribeReport: SyncCloudCallReport?
    /// Whether the system key-value store accepted the last sync request (diagnostics only).
    @ObservationIgnored var lastSynchronizeAccepted: Bool?
    /// When the last sync request was made (diagnostics only).
    @ObservationIgnored var lastSynchronizeAt: Date?

    /// The last synced source list the engine produced and how far its delivery got.
    struct PendingApply {
        var sources: [Source]
        var effects: SourcesApplyEffects
        /// `applySynced` accepted the job (applied, or queued behind a user commit). `false` = refused or its save
        /// failed: local snapshots stay unpublished until a re-delivery succeeds.
        var delivered: Bool
        /// What the engine saw when it computed `sources` (minus not-yet-landed adds): the base of every rebase.
        var base: [Source] = []
        /// Added sources seen present locally at least once: a later absence is a user deletion, not a gap.
        var seen: Set<SourceID> = []
    }

    init(
        engine: SyncEngine, store: any KeyValueSyncStoring, stateStore: SyncLocalStateStore,
        transport: any SecretsTransport, secretStore: any SecretStore,
        loadSecrets: @escaping @Sendable (SourceID) async throws -> SourceSecrets?,
        secretStateFile: URL,
        preferences: PreferencesStore, sources: SourcesStore, matches: MatchStore,
        applyPolicy: @escaping @Sendable (KeychainSyncPolicy) async -> Void = { _ in },
        migrateKeychain: (@Sendable () async throws -> KeychainMigrationReport)? = nil,
        synthesizesInitialSync: Bool = false,
        debounce: Duration = .seconds(1),
        sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) },
        contactWait: Duration = .seconds(10),
        contactSleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) },
        now: @escaping @Sendable () -> Date = { Date() },
        inert: Bool = false
    ) {
        self.engine = engine
        self.store = store
        self.stateStore = stateStore
        self.transport = transport
        self.loadSecrets = loadSecrets
        self.preferences = preferences
        self.sources = sources
        self.matches = matches
        self.applyPolicy = applyPolicy
        self.migrateKeychain = migrateKeychain
        self.synthesizesInitialSync = synthesizesInitialSync
        self.debounce = debounce
        self.sleep = sleep
        self.contactWait = contactWait
        self.contactSleep = contactSleep
        self.now = now
        self.isInert = inert
        let box = consent
        let issuer = SyncStampIssuer(now: now)
        self.issuer = issuer
        self.secretFile = SyncSecretStateFile(url: secretStateFile)
        let outbound = SyncOutboundFence()
        self.outboundFence = outbound
        self.service = SecretSyncService(
            local: secretStore, transport: transport,
            isSyncEnabled: { box.isEnabled }, nextStamp: { await issuer.next() },
            state: SyncSecretStateFile.load(from: secretStateFile),
            canSend: { await outbound.allows($0) })
        outbound.check = { [weak self] record in self?.mayUpload(record) ?? false }
    }

    // MARK: Lifecycle

    /// See the type documentation for the order. Idempotent.
    func start() async {
        guard !isInert, !started else { return }
        started = true
        await waitForStoresLoaded()
        restoredFromCloud = sources.loadOrigin == .missing
        await gate.run { await self.startLocked() }
    }

    private func waitForStoresLoaded() async {
        while !sources.hasLoaded { try? await Task.sleep(for: .milliseconds(10)) }
    }

    private func startLocked() async {
        // 1. Consent first, so the Keychain policy is right before anything else touches an item.
        let load = await stateStore.load()
        firstJoinOpen = load.state.documents[SyncKeys.sources] == nil
        let enabled = load.consent == .enabled
        consentHeld = load.consent == .held
        consentRead = true
        await setConsent(enabled)
        if enabled, !load.state.keychainMigrated, let migrateKeychain {
            if let report = try? await migrateKeychain(), report.failed == 0 {
                var marked = load.state
                marked.keychainMigrated = true
                try? await stateStore.save(marked)
            }
            keychainMigrationDone = true
        }
        // 2. Hooks before the engine starts, so an edit made while it starts is not lost (it flushes at the end).
        installHooks()
        let outcome = await engine.start(local: snapshotProvider)
        await afterEngineStartForTesting?()
        let saved = await stateStore.load().state
        deviceID = saved.device
        await issuer.configure(device: saved.device, floor: await secretClockFloor(saved))
        sources.credentialGate = self
        await apply(outcome, rebind: true)
        settleStart()  // an aborted first pass (apply(nil)) has NO verdict: the gate keeps denying, it never falls back to allow
        // 3. Listen, then ask the system to sync.
        startListening()
        _ = requestSynchronize()
        if engine.isAwaitingCloudContact, synthesizesInitialSync {
            let keys = SyncKeys.all.filter { store.data(forKey: $0) != nil }
            await remoteLocked(KeyValueSyncChange(reason: .initialSync, keys: keys))
        } else {
            await refreshLocked()
        }
        if enabled { await subscribeForPush() }
        armContactWake()  // once per epoch, after the first request (see `SyncCoordinator+ContactWake.swift`)
        // 4. Secrets.
        await secretsCycle()
        ready = true
        if dirty { await publishLocalLocked(rebind: true) }  // the gate is already held here
    }

    func handleScenePhase(_ phase: ScenePhase) async {
        guard !isInert, started else { return }
        switch phase {
        case .background:
            await flushNow()
        case .active:
            await gate.run {
                _ = self.requestSynchronize()
                await self.refreshLocked()
            }
            await secretsCycle()
        default:
            break
        }
    }

    /// Turns sync on or off. A flag that cannot be written changes nothing.
    ///
    /// NOTE for the Task 10/11/12 UI: the `guard` below silently ignores a request that equals the current state,
    /// and a failed flag write silently reverts (`isEnabled` stays as it was). A toggle must therefore bind to
    /// `isEnabled` (and read it back), not to its own optimistic state, and must not show "turned on" from the call
    /// returning.
    func setEnabled(_ enabled: Bool) async {
        guard !isInert, started, enabled != isEnabled else { return }
        await gate.run {
            let previous = self.isEnabled
            await self.publishLocalLocked(rebind: true)
            guard self.isDeliveredOrNone else { return }
            if !enabled { await self.setConsent(false) }
            do {
                let outcome = try await self.engine.setEnabled(enabled, local: self.snapshotProvider)
                self.consentHeld = false  // the flag was just written: consent is known again
                if enabled {
                    await self.setConsent(true)
                    if !self.keychainMigrationDone, let migrate = self.migrateKeychain {
                        _ = try? await migrate()
                        self.keychainMigrationDone = true
                    }
                }
                await self.apply(outcome, rebind: true)
            } catch {
                await self.setConsent(previous)
                self.refreshPublished()
            }
        }
        if enabled {
            armContactWake()
            await subscribeForPush()
            await secretsCycle()
        }
    }

    /// `useOther: false` keeps the winner; `true` restores the other side's value as a fresh explicit edit. A
    /// restored connection field blocks requests until the credentials are validated again.
    func resolve(_ conflict: SyncConflict, useOther: Bool) async {
        guard !isInert, started else { return }
        await gate.run {
            await self.publishLocalLocked(rebind: true)
            guard self.isDeliveredOrNone else { return }
            await self.apply(
                await self.engine.resolve(conflict, useOther: useOther, local: self.snapshotProvider), rebind: false)
        }
    }

    func dismiss(_ conflict: SyncConflict) async {
        guard !isInert, started else { return }
        await gate.run {
            await self.engine.dismiss(conflict)
            self.refreshPublished()
        }
    }

    /// Stops listening (tests and teardown).
    func stop() {
        debounceTask?.cancel()
        cancelContactWake()
        listenTasks.forEach { $0.cancel() }
        listenTasks = []
    }

    /// Test seam: resolves once the background credential refreshes and uploads started so far have finished.
    /// `refreshTasks` is bookkeeping for those fire-and-forget tasks only: it is NOT a sync-complete signal, and
    /// Task 10's UI must keep it (and `waitForRefreshes()`) out of any user-facing "synced" or "up to date" state.
    func waitForRefreshes() async {
        while let task = refreshTasks.first {
            refreshTasks.removeFirst()
            await task.value
        }
    }

    // MARK: Consent

    /// Flips the effective consent and the Keychain policy together: OFF clears the consent first, ON applies the
    /// policy first.
    private func setConsent(_ enabled: Bool) async {
        if enabled {
            await applyPolicy(.sourcesOnly)
            consent.isEnabled = true
        } else {
            consent.isEnabled = false
            await applyPolicy(.never)
        }
        isEnabled = enabled
        refreshPublished()
    }

    // MARK: Local edits

    private func installHooks() {
        preferences.onLocalChange = { [weak self] _ in self?.scheduleLocalFlush() }
        matches.onLocalChange = { [weak self] _ in self?.scheduleLocalFlush() }
        sources.onLocalChange = { [weak self] _, deleted in
            guard let self else { return }
            self.pendingDeleted.formUnion(deleted)
            self.scheduleLocalFlush()
        }
    }

    /// Debounced: the latest edit restarts the 1 s timer, so a burst becomes one pass.
    func scheduleLocalFlush() {
        localGeneration += 1
        dirty = true
        debounceTask?.cancel()
        let wait = debounce
        let sleep = sleep
        debounceTask = Task { [weak self] in
            do { try await sleep(wait) } catch { return }
            guard !Task.isCancelled, let self else { return }
            await self.publishLocal(rebind: true)
        }
    }

    /// `.background`: no waiting for the timer.
    func flushNow() async {
        debounceTask?.cancel()
        await publishLocal(rebind: true)
        await flushSecrets()
    }

    /// Reports the local stores to the engine and applies what comes back. Never while a synced source list
    /// failed to land (the engine would diff a local view that lacks it): the edit stays dirty and the next
    /// trigger re-delivers first.
    func publishLocal(rebind: Bool) async {
        guard started else { return }
        await gate.run { await self.publishLocalLocked(rebind: rebind) }
    }

    /// Records the local edits with the engine (`localChanged`), applies what comes back, then replays remote
    /// changes that were waiting. The engine records only what `localChanged` reports (a `refresh` or
    /// `remoteChanged` would silently baseline an unreported edit away), so EVERY engine call in this class is
    /// preceded by this one.
    func publishLocalLocked(rebind: Bool) async {
        var attempts = 0
        var again = true
        while again, attempts < 3 {
            attempts += 1
            again = false
            guard await prepareEngineCall() else {
                dirty = true
                return
            }
            if pendingSwitch != nil {
                await runPendingSwitchLocked()
                guard pendingSwitch == nil else {  // still blocked: nothing write-capable may run
                    dirty = true
                    return
                }
            }
            dirty = false
            let outcome = await engine.localChanged(snapshotProvider)
            if outcome != nil { pendingDeleted.subtract(lastProvidedDeleted) }
            // A rebased outcome means the user edited mid-pass: report that edit with a fresh pass.
            again = await apply(outcome, rebind: rebind)
            if outcome == nil { dirty = true }
        }
        await replayDeferredLocked()
    }

    /// Delivers the pending synced list; `false` while it has not landed (the engine must not be called: it would
    /// diff a local view that lacks it).
    func prepareEngineCall() async -> Bool {
        await deliverPending()
        return isDeliveredOrNone
    }

    var isDeliveredOrNone: Bool { pendingApply?.delivered ?? true }

    func replayDeferredLocked() async {
        while isDeliveredOrNone, !deferredChanges.isEmpty {
            let change = deferredChanges.removeFirst()
            await apply(await engine.remoteChanged(change, local: snapshotProvider), rebind: true)
        }
    }

    /// One key-value change: local edits first, then the change (deferred while a synced list is stuck).
    func remoteLocked(_ change: KeyValueSyncChange) async {
        if change.reason == .accountChange {
            // `handleRemote` announced it before the gate; an earlier queued operation may already have consumed it
            // (then there is nothing left to do: an announcement is never queued twice).
            await runPendingSwitchLocked()
            return
        }
        await publishLocalLocked(rebind: true)
        guard isDeliveredOrNone else {
            deferredChanges.append(change)
            return
        }
        if await apply(await engine.remoteChanged(change, local: snapshotProvider), rebind: true) {
            await publishLocalLocked(rebind: true)
        }
        armContactWake()
    }

    /// An account change must reach the engine BEFORE any write-capable call: with identical (or empty, tvOS)
    /// fingerprints a plain `localChanged` would not see the switch and could write the old account's retained
    /// documents into the new one before the push hold installs. So the change goes straight to `remoteChanged`
    /// (which forces the switch and runs pull-only), and a blocked delivery keeps it parked in `pendingSwitch`,
    /// where every later engine call drains it first. An edit still unreported is first recorded durably WITHOUT a
    /// pass (`recordLocalEdit`: it survives a relaunch and never lifts the hold); only a NEW explicit edit releases
    /// the hold.
    func runPendingSwitchLocked() async {
        guard let announced = pendingSwitch else { return }
        await deliverPending()
        guard isDeliveredOrNone else { return }  // still blocked: the durable marker (`handleRemote`) keeps the fence
        if dirty {
            dirty = false
            if await engine.recordLocalEdit(snapshotProvider) { pendingDeleted.subtract(lastProvidedDeleted) } else { dirty = true }
        }
        await apply(
            await engine.remoteChanged(announced.change, local: snapshotProvider, announcement: announced.id), rebind: true)
        // Consumed only NOW, after the engine installed the hold: through the edit's persistence and the switch pass
        // every outbound fence (`mayUpload`, the engine's write fence) stays active. A newer announcement survives.
        if pendingSwitch?.id == announced.id { pendingSwitch = nil }
        armContactWake()
    }

    func refreshLocked() async {
        await publishLocalLocked(rebind: true)
        guard isDeliveredOrNone else { return }
        if await apply(await engine.refresh(local: snapshotProvider), rebind: true) {
            await publishLocalLocked(rebind: true)
        }
        armContactWake()
    }

    // MARK: Snapshots

    var snapshotProvider: SyncSnapshotProvider {
        { [self] in
            lastProvidedDeleted = pendingDeleted
            let snapshot = SyncSnapshot(
                preferences: preferences.preferences, sources: effectiveSources(), deletedSources: pendingDeleted,
                overrides: matches.overrides)
            passBase = snapshot
            providedGeneration = localGeneration
            afterSnapshotForTesting?()
            return snapshot
        }
    }

    /// The sources store's list with the not-yet-landed part of the last synced list laid over it: sources the
    /// engine believes were added but the store has not applied yet are present, and ones it believes deleted are
    /// absent. Once the store caught up (or the user removed an added source) the overlay drops.
    func effectiveSources() -> [Source] {
        var list = sources.sources
        guard var pending = pendingApply else { return list }
        let present = Set(list.map(\.id))
        pending.seen.formUnion(pending.effects.added.intersection(present))
        for id in pending.effects.deleted where present.contains(id) { list.removeAll { $0.id == id } }
        for source in pending.sources
        where pending.effects.added.contains(source.id) && !present.contains(source.id)
            && !pending.seen.contains(source.id) && !pending.effects.deleted.contains(source.id)
            && !pendingDeleted.contains(source.id) {
            list.append(source)
        }
        let landed = pending.effects.added.allSatisfy { present.contains($0) || pending.seen.contains($0) }
            && pending.effects.deleted.allSatisfy { !present.contains($0) }
        pendingApply = landed && pending.delivered ? nil : pending
        return list
    }

    // MARK: Applying outcomes

    /// Applies one engine outcome: `nil` and stale outcomes are retried on the next trigger, never applied.
    ///
    /// A local edit that landed AFTER the engine read its snapshot (`localGeneration` moved) is never overwritten:
    /// preferences, overrides and the source list are REBASED onto the live stores (`SyncRebase`: remote changes
    /// kept, the user's edit kept and winning on conflict), the edit stays dirty and a fresh pass records it (the
    /// engine's baseline stays the remote value, so the pass diffs exactly the edit). Returns `true` when a rebase
    /// changed what was applied (the caller runs that fresh pass).
    ///
    /// Preferences and overrides are written together, synchronously, right after the plan is computed; the plan
    /// is recomputed (up to 3 times) if an edit lands in the await window between them (the test-only
    /// `beforeWriteForTesting` seam is that window), and the last attempt computes and writes with no await at all.
    /// The source list is rebased again on every delivery (`deliverPending`), so an edit that lands while the
    /// store holds the job back is preserved too.
    @discardableResult
    func apply(_ outcome: SyncEngineOutcome?, rebind: Bool) async -> Bool {
        refreshPublished()
        guard let outcome, outcome.generation == engine.generation else {
            needsRetry = true
            return false
        }
        needsRetry = false
        await beforeApplyForTesting?(outcome)
        let reconciled = await reconcilePairs(rebind: rebind)
        // A verdict exists only if the pairs were really reconciled (or sync is off: nothing synced can have changed a
        // connection). An empty outcome (account unavailable, still waiting for cloud contact) is NOT one. The gate may answer NOW. Delivering the synced library below can start refreshes that ask
        // the gate, and `apply` must not wait on them while they wait on the verdict (a deadlock).
        // The deny-mode release (`settleStart`) happens HERE, before any delivery below: a delivered list can start refreshes that
        // wait on the gate, and `apply` must not wait on them (a deadlock) while readiness is false.
        if rebind, consentRead {
            if reconciled || (!isEnabled && !consentHeld) { markVerdictReady() } else { settleStart() }
        }
        var rebased = false
        var attempts = 0
        while true {
            let stamp = localGeneration
            let raced = localGeneration != providedGeneration
            let base = passBase
            var preferencesPlan: Preferences?
            var overridesPlan: MatchOverrides?
            var edited = false
            if let applied = outcome.preferences {
                if raced, let base, preferences.preferences != base.preferences {
                    preferencesPlan = SyncRebase.preferences(base: base.preferences, theirs: applied, mine: preferences.preferences)
                    edited = true
                } else {
                    preferencesPlan = applied
                }
            }
            if let applied = outcome.overrides {
                if raced, let base, matches.overrides != base.overrides {
                    overridesPlan = SyncRebase.overrides(base: base.overrides, theirs: applied, mine: matches.overrides)
                    edited = true
                } else {
                    overridesPlan = applied
                }
            }
            if attempts < 3 {
                await beforeWriteForTesting?()
                if localGeneration != stamp {
                    attempts += 1
                    continue  // an edit landed in the await window: abort this write and plan again
                }
            }
            if let plan = preferencesPlan { preferences.applySynced(plan) }
            if let plan = overridesPlan { matches.applySynced(plan) }
            rebased = edited
            break
        }
        if localGeneration != providedGeneration { dirty = true }
        if let list = outcome.sources {
            let effects = Self.applyEffects(outcome.sourceEffects)
            let previous = pendingApply
            let combined = previous.map { $0.effects.union(effects) } ?? effects
            let present = Set(sources.sources.map(\.id))
            // The engine's view, minus sources it only believes were added (not landed yet: not user removals).
            let base = (passBase?.sources ?? []).filter { present.contains($0.id) || !(previous?.effects.added.contains($0.id) ?? false) }
            if localGeneration != providedGeneration,
               SyncRebase.sources(base: base, theirs: list, mine: sources.sources) != list {
                rebased = true
            }
            pendingApply = PendingApply(
                sources: list, effects: combined, delivered: false, base: base, seen: previous?.seen ?? [])
            await deliverPending()
        }
        refreshPublished()
        await persistSecretState()
        await refreshAwaiting()
        return rebased
    }

    /// Hands the pending synced list to the store; re-delivered on every trigger until it lands.
    func deliverPending() async {
        guard var pending = pendingApply else { return }
        let present = Set(sources.sources.map(\.id))
        if pending.delivered, pending.effects.added.allSatisfy({ present.contains($0) || pending.seen.contains($0) }),
           pending.effects.deleted.allSatisfy({ !present.contains($0) }) {
            pendingApply = nil
            return
        }
        // Rebased on every delivery: an edit made since the engine computed the list is never written over.
        let list = SyncRebase.sources(base: pending.base, theirs: pending.sources, mine: sources.sources)
        pending.delivered = failDeliveryForTesting ? false : await sources.applySynced(list, effects: pending.effects)
        pendingApply = pending
    }

    func setAwaiting(_ ids: Set<SourceID>) {
        if ids != awaitingCredentials { awaitingCredentials = ids }
    }

    func refreshPublished() {
        availability = isInert ? .disabled : engine.availability
        conflicts = engine.conflicts
    }

    static func applyEffects(_ effects: SourceSyncEffects) -> SourcesApplyEffects {
        SourcesApplyEffects(
            added: effects.added, deleted: effects.deleted, renamed: effects.renamed,
            enabledChanged: effects.enabledChanged, reordered: effects.reordered)
    }

    private func secretClockFloor(_ saved: SyncLocalState) async -> SyncStamp? {
        let state = await service.state
        let stamps = Array(state.appliedStamps.values) + Array(state.localIntentStamps.values) + [saved.lastStamp].compactMap { $0 }
        return stamps.max()
    }
}
