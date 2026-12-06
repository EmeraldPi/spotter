import Foundation
import SpotterModels
import Storage

/// Joins the local Keychain store, the secrets transport and the config-to-credential binding for ONE device.
///
/// It does not schedule anything: the coordinator (Task 9) decides when to call `publish`, `remove`, `flush`
/// and `receive` (on local commits, on `.active`, on `transport.remoteChanges`).
///
/// ### Sync switch and scope (D3)
/// `isSyncEnabled` is consulted on every call. With sync OFF nothing reaches the transport and nothing is
/// queued: `publish` and `remove` do no CloudKit work at all, `receive` writes nothing. `remove` with sync OFF
/// is a purely local delete; whether that touches only the device-only Keychain variant is the local store's
/// policy (`KeychainSecretStore` must be `.never` while sync is off and `.sourcesOnly` while it is on, switched
/// together with `isSyncEnabled`). The `cache-key` item is never an input to anything here.
///
/// ### Binding
/// The service owns the `CredentialBinding` and exposes `mayRequest(sourceID:)`. The coordinator keeps the
/// config side current with `setConfig(_:for:localEdit:)`: on every change of the synced metadata (or its
/// removal), and on every LOCAL connection edit. `setConfig` is idempotent for an identical pair; a local edit the
/// stamps cannot show (a path-only server edit, an email-username edit) passes `localEdit: true`, which always
/// issues a new fencing generation. A request needs the revisions AND the generations to match. The credential
/// side is satisfied ONLY by explicit local validation (`commitValidated` / `markValidated`, Task 8) or by
/// `receive` atomically applying a record whose pair equals the current one. The working pair map and the
/// binding are part of `state`, so a restart resumes with both (an identical `setConfig` then changes nothing).
///
/// ### Fences and per-source exclusion
/// Every explicit local change of a source (`setConfig` with a real change, `markValidated`, `commitValidated`,
/// `remove`) advances THAT source's fence. `receive` captures the fences before its first suspension and processes
/// each record under its source's lock. After taking the lock and before any mutation it checks task
/// cancellation, consent and the source's fence; then it re-checks the fence and pair before AND after every
/// mutation. A change of ANOTHER source never affects this source's apply. A stale apply with zero writes touches
/// nothing; a stale apply after its Keychain write explicitly INVALIDATES the binding (requests stay blocked until
/// a fresh validated apply) and never restores old state over newer state. `commitValidated`, `markValidated` and
/// `remove` take the same lock (a second caller waits; only the owner's token releases it); while it is held
/// `mayRequest` is false.
///
/// ### Watermark, queue and tombstones
/// `state.appliedStamps` (the CloudKit watermark) moves only for a record confirmed in the cloud (read-back stamp
/// EQUAL to ours) or applied from it. Validation and queued uploads move only `localIntentStamps`, a floor that
/// keeps older records out. Queued losers are discarded only AFTER the commit of the record that beat them; an
/// ignored, held, declined or failed receive leaves the queue exactly as it was. `uploadedSources` is the proof
/// that this device wrote the source to CloudKit (a confirmed live upload adds it; nothing else does): `remove`
/// writes a tombstone only for those sources.
///
/// ### Unpublished local edits (dirty hold)
/// `publish` and `commitValidated` mark the source dirty; a confirmed upload (or a superseding winner, `remove`, a
/// local-only skip) clears it. While dirty, `receive` answers `.held(.localEditPending)` for that source: nothing
/// is adopted or dropped, and the coordinator re-delivers the records after the next confirmed upload. `remove`
/// also dequeues the source's queued LIVE record, so a never-uploaded record cannot upload after the delete.
///
/// ### Atomic apply, same-origin path edits (C2)
/// A record NEWER than the last applied one is applied as a whole: secrets, then the connection (the REQUIRED
/// `applyConnection`, with `.adopt`), written together and rolled back together; the binding and watermark advance
/// only after both succeed. An applier that declines (`false`) or throws means NOT applied. An older or equal
/// record writes no secrets and only fills missing supplement fields (`.fillMissing`), except a replay of exactly
/// the last confirmed record while the binding is not satisfied (after a restart, say), which is applied again so
/// it binds.
///
/// POINTERS for Task 9 (not implemented here): upload a record on EVERY connection-affecting local edit,
/// including path-only server edits and email-username edits whose KVS projection is unchanged; apply the KVS
/// deletion together with a tombstone's removal and pass `kvsTombstones`; pass the `Source` to `remove` and keep
/// the source's pair (`setConfig`) until the removal is done; persist `state` only after each call returns; treat
/// `.aborted` outcomes as "a newer local change owns the source". A cancelled tombstone
/// (`RemoveOutcome.deletedTombstoneCancelled`, `SecretsFlushResult.cancelledTombstones`) is final for the secrets;
/// the metadata merge decides whether the source comes back. Local credential commits (Task 8) go through
/// `commitValidated`, and only a `true` result means the credentials are current.

public actor SecretSyncService {
    public enum PublishOutcome: Sendable, Equatable {
        case skippedSyncOff
        /// An Xtream source with no http(s) server: its secrets stay local, nothing is uploaded or queued.
        case skippedLocalOnly
        /// Saved and confirmed by read-back (stamp equal to ours): the watermark moved.
        case uploaded
        /// Recorded locally; the transport is unavailable or the stored record is not confirmed yet, the record
        /// waits in the outbox. The watermark did not move.
        case queued
        /// The server already held a strictly newer record: nothing of ours was written, our record stays
        /// queued and the winner is returned (apply it with `receive`, which then discards ours). The local
        /// watermark was not advanced.
        case superseded(winner: SecretRecord)
        /// The server's record for this source is unreadable and was kept; ours stays queued.
        case blocked
        /// `replay` found the cloud already holding exactly the persisted intent's stamp: confirmed, nothing sent.
        case alreadyPublished
        /// A newer local change of the source arrived while the record was being stamped: nothing was queued
        /// (the newer change publishes its own record).
        case aborted
    }

    public enum RemoveOutcome: Sendable, Equatable {
        /// Sync ON and this device had uploaded the source: local copies removed and a tombstone uploaded or queued.
        case deletedAndTombstoned
        /// Sync OFF, or no proof this device ever wrote the source to CloudKit: local delete only; nothing queued.
        case deletedLocalOnly
        /// Local copies removed; the cloud holds a strictly NEWER live record for the source, so the tombstone was
        /// cancelled (dropped, not retried). The metadata merge decides whether the source comes back.
        case deletedTombstoneCancelled
        /// Cancelled, or a newer local change of the source arrived before anything was deleted: nothing was done.
        case aborted
    }

    public enum ConnectionApplyMode: Sendable, Equatable {
        /// A newer record: take the whole connection (`SecretPayload.adopting`).
        case adopt
        /// An older or equal record: fill what is missing only (`SecretPayload.filling`).
        case fillMissing
    }

    /// Applies the connection part of a record to the local source (persisting it). Called after the secrets
    /// write and before the binding or watermark move. Returns `false` to decline (nothing was applied); declining
    /// or throwing rolls the secrets back and marks nothing.
    public typealias ConnectionApplier = @Sendable (SourceID, SecretPayload, ConnectionApplyMode) async throws -> Bool

    public enum ReceiveOutcome: Sendable, Equatable {
        /// A newer record, applied atomically (secrets + connection).
        case applied(supplements: SecretPayload)
        /// An older or equal record: only missing supplement fields were filled, no secrets written.
        case filled(supplements: SecretPayload)
        case removed
        /// "Needs login": nothing written, retried later.
        case held(SecretHoldReason)
        case ignored
        case syncOff
        /// The applier declined: rolled back, nothing marked, nothing dequeued; retried later.
        case declined
        /// The write or the connection apply failed and was rolled back; nothing recorded, retried later.
        case failed
    }

    private let local: any SecretStore
    private let transport: any SecretsTransport
    private let outbox: SecretsOutbox
    private let isSyncEnabled: @Sendable () async -> Bool
    private let nextStamp: @Sendable () async -> SyncStamp
    private var binding: CredentialBinding
    /// The CloudKit watermark: confirmed uploads and applied records only.
    private var applied: [SourceID: SyncStamp]
    /// Local intents (validated commits, queued uploads, removals): a floor against older records, never sync evidence.
    private var localIntent: [SourceID: SyncStamp]
    /// Proof of a prior CloudKit write by this device: a confirmed live upload adds the source, nothing else does.
    private var uploaded: Set<SourceID>
    /// Sources with a local connection/credential edit that is not confirmed in the cloud yet (set by `publish`
    /// and `commitValidated`, cleared by a confirmed upload, a superseding winner, `remove` or a local-only
    /// skip). Incoming records for them are HELD, not adopted. In memory: the coordinator re-publishes from the
    /// Keychain after a restart, which sets it again.
    private var dirty: Set<SourceID> = []
    /// Sources whose newest intent is being made durable right now (write-ahead): `replay` leaves them alone.
    private var staging: [SourceID: Int] = [:]

    private func beginStaging(_ id: SourceID) { staging[id, default: 0] += 1 }
    private func endStaging(_ id: SourceID) {
        let left = staging[id, default: 0] - 1
        staging[id] = left > 0 ? left : nil
    }
    /// The authoritative current pair per source (restored from `state`).
    private var current: [SourceID: ConfigStamps]
    /// Per source, advanced by every explicit local change of that source.
    private var fence: [SourceID: Int] = [:]
    private var fenceCounter = 0
    /// Per-source mutual exclusion: the owner token of the source's lock, and the waiters in arrival order.
    private var holders: [SourceID: UUID] = [:]
    private var waiters: [SourceID: [(token: UUID, resume: CheckedContinuation<Void, Never>)]] = [:]

    /// - Parameters:
    ///   - local: this device's secret store (the Keychain; `InMemorySecretStore` in tests).
    ///   - isSyncEnabled: the effective consent (flag and `sync.json` reconciled by the coordinator).
    ///   - nextStamp: issues record stamps from the device's persisted hybrid clock.
    ///   - state: the persisted state; the binding AND the working pair map resume from it.
    ///   - canSend: the outbound fence, asked for EACH record right before it is sent (see `SecretsOutbox`).
    public init(
        local: any SecretStore, transport: any SecretsTransport,
        isSyncEnabled: @escaping @Sendable () async -> Bool, nextStamp: @escaping @Sendable () async -> SyncStamp,
        state: SecretSyncState = SecretSyncState(),
        canSend: @escaping @Sendable (SecretRecord) async -> Bool = { _ in true }
    ) {
        self.local = local
        self.transport = transport
        self.outbox = SecretsOutbox(transport: transport, canSend: canSend)
        self.isSyncEnabled = isSyncEnabled
        self.nextStamp = nextStamp
        self.binding = state.binding
        self.applied = state.appliedStamps
        self.localIntent = state.localIntentStamps
        self.uploaded = state.uploadedSources
        self.current = state.configPairs
    }

    /// Only committed facts: the binding and watermarks move after a successful apply, never before.
    public var state: SecretSyncState {
        SecretSyncState(
            binding: binding, appliedStamps: applied, localIntentStamps: localIntent, uploadedSources: uploaded,
            configPairs: current)
    }
    public var pendingUploads: Int { get async { await outbox.pendingCount } }

    /// The gate SourcesStore consults before any provider request (Task 8). False while any secrets operation
    /// holds the source, and whenever the binding's revisions or fencing generations differ.
    public func mayRequest(sourceID: SourceID) -> Bool {
        holders[sourceID] == nil && binding.mayRequest(sourceID: sourceID)
    }

    /// Records the connection stamps of the source's CURRENT synced metadata (`nil` forgets them). Idempotent for
    /// an identical pair. Pass `localEdit: true` for a local connection edit the stamps cannot show (path-only
    /// server, email username): it always issues a new fencing generation. Any real change blocks requests until
    /// credentials are committed for it and makes an in-flight receive of THIS source abort.
    public func setConfig(_ stamps: ConfigStamps?, for id: SourceID, localEdit: Bool = false) {
        if !localEdit, current[id] == stamps, binding.config[id] == stamps?.revision { return }
        bump(id)
        current[id] = stamps
        binding.setConfig(stamps?.revision, for: id)
    }

    /// Explicit local-validation success for credentials already written by the caller: they now belong to
    /// `stamps`. Waits for any secrets operation on the source. Returns whether the binding was satisfied.
    @discardableResult
    public func markValidated(_ stamps: ConfigStamps, for id: SourceID) async -> Bool {
        let mine = bump(id)
        let token = await acquire(id)
        defer { release(id, token) }
        guard !Task.isCancelled, fence[id] == mine, current[id] == stamps else { return false }
        binding.setCredential(stamps.revision, for: id)
        return true
    }

    /// The local credential commit (Task 8): writes `secrets`, then marks them validated for `stamps`, under the
    /// source's lock. Returns `true` ONLY if the source was unchanged through the whole commit (write and stamp);
    /// otherwise `false` and callers must not treat the credentials as current. A change after the write
    /// invalidates the binding. Never moves the CloudKit watermark.
    public func commitValidated(secrets: SourceSecrets, for id: SourceID, stamps: ConfigStamps) async throws -> Bool {
        let mine = bump(id)
        let token = await acquire(id)
        defer { release(id, token) }
        let unchanged = { [unowned self] in self.fence[id] == mine && self.current[id] == stamps }
        guard !Task.isCancelled, unchanged() else { return false }
        try await local.setSourceSecrets(secrets, for: id)
        guard unchanged() else { binding.invalidate(id); return false }
        let stamp = await nextStamp()
        guard unchanged() else { binding.invalidate(id); return false }
        binding.setCredential(stamps.revision, for: id)
        localIntent[id] = max(localIntent[id] ?? stamp, stamp)
        dirty.insert(id)  // unpublished until a confirmed upload
        return true
    }

    // MARK: Upload

    /// Publishes the source's secrets after a local connection-affecting commit. Never satisfies the binding; the
    /// watermark (and the upload proof) move only for a confirmed upload.
    ///
    /// WRITE-AHEAD: `persistIntent` runs after the record's stamp is allocated but BEFORE the record is visible to any
    /// send path (it is enqueued only afterwards), and it must report success. The caller saves the secret state there,
    /// so the exact stamp of the intent is durable before CloudKit can accept it. If the save fails nothing is queued
    /// or sent (`queued`): the intent stays owed in memory and `replay` retries the SAME stamp (a competing flush or
    /// sweep cannot see it meanwhile). After a crash `replay` likewise confirms or retries that ORIGINAL intent.
    public func publish(
        secrets: SourceSecrets, source: Source, configStamps: ConfigStamps,
        persistIntent: (@Sendable (SyncStamp) async -> Bool)? = nil
    ) async -> PublishOutcome {
        let id = source.id
        let mine = fence[id]
        guard await isSyncEnabled() else { return .skippedSyncOff }
        guard let payload = SecretPayload.make(secrets: secrets, source: source) else {
            dirty.remove(id)  // nothing is ever uploaded for it: no unpublished edit to wait for
            return .skippedLocalOnly
        }
        let stamp = await nextStamp()
        guard fence[id] == mine else { return .aborted }
        let record = SecretRecord.live(sourceID: id, payload: payload, configStamps: configStamps, stamp: stamp)
        localIntent[id] = max(localIntent[id] ?? stamp, stamp)
        dirty.insert(id)
        beginStaging(id)  // the intent exists in memory but is not durable yet: no send path may act on it
        // The acknowledgement is for THIS stamp: the callback is told which one, and a save that cannot vouch for it
        // reports failure.
        let durable = await persistIntent?(stamp) ?? true
        endStaging(id)
        guard durable else { return .queued }  // nothing was exposed to the outbox; `replay` retries this stamp
        // Ownership after the save: the source was not changed, and no newer intent replaced ours meanwhile (a newer
        // publisher owns the edit now; sending this older stamp would send the same edit twice).
        guard fence[id] == mine, localIntent[id] == stamp else { return .aborted }
        await outbox.enqueue(record)
        let result = await absorb(outbox.flush())
        // Only THIS source's conflict is reported here; other queued records keep their own winners.
        if let winner = result.superseded.first(where: { $0.sourceID == id }) { return .superseded(winner: winner) }
        if result.blocked.contains(id) { return .blocked }
        return result.confirmed[id] == stamp ? .uploaded : .queued
    }

    /// Replays the source's persisted ORIGINAL intent (`localIntent`, newer than the confirmed watermark) after the
    /// in-memory queue was lost (a relaunch, a crash). It never allocates a newer stamp:
    /// - the cloud already holds exactly that stamp (it landed before the confirmation was saved): confirm it, send nothing;
    /// - the cloud holds an older record or none: send the SAME record (same stamp) once the outbound fence allows it;
    /// - the cloud holds a strictly newer record (a peer edited meanwhile): never overwrite it, return it as the winner
    ///   for `receive`.
    /// An unreachable cloud leaves everything as it was (`queued`); the next cycle retries.
    public func replay(
        secrets: SourceSecrets, source: Source, configStamps: ConfigStamps,
        persistIntent: (@Sendable (SyncStamp) async -> Bool)? = nil
    ) async -> PublishOutcome {
        let id = source.id
        let mine = fence[id]
        guard staging[id, default: 0] == 0 else { return .queued }  // a publish is still making this very intent durable
        guard await isSyncEnabled() else { return .skippedSyncOff }
        guard let intent = localIntent[id], applied[id].map({ intent > $0 }) ?? true else { return .aborted }
        guard let payload = SecretPayload.make(secrets: secrets, source: source) else {
            dirty.remove(id)
            return .skippedLocalOnly
        }
        let stored: SecretRecord?
        do { stored = try await transport.fetch(id) } catch { return .queued }
        // Ownership after the fetch: the intent this replay captured must still be THE intent. A publisher that
        // advanced it meanwhile (no fence change) owns the edit; this older stamp must never reach the outbox.
        guard fence[id] == mine, localIntent[id] == intent else { return .aborted }
        if let stored {
            if stored.stamp > intent {
                dirty.remove(id)
                return .superseded(winner: stored)
            }
            if stored.stamp == intent, !stored.isDeleted {
                applied[id] = max(applied[id] ?? intent, intent)
                uploaded.insert(id)
                dirty.remove(id)
                return .alreadyPublished
            }
        }
        // Write-ahead again: the exact stamp is durable before the record can reach any send path (an earlier save may
        // have failed, or the process may have restarted since).
        dirty.insert(id)
        beginStaging(id)
        let durable = await persistIntent?(intent) ?? true
        endStaging(id)
        guard durable else { return .queued }
        // Ownership again after the save, before the record becomes visible to any send path.
        guard fence[id] == mine, localIntent[id] == intent else { return .aborted }
        await outbox.enqueue(SecretRecord.live(sourceID: id, payload: payload, configStamps: configStamps, stamp: intent))
        let result = await absorb(outbox.flush())
        if let winner = result.superseded.first(where: { $0.sourceID == id }) { return .superseded(winner: winner) }
        if result.blocked.contains(id) { return .blocked }
        return result.confirmed[id] == intent ? .uploaded : .queued
    }

    /// Deletes the source's local secrets (both Keychain variants with sync ON). A tombstone carrying the source's
    /// current pair is written ONLY with proof that this device wrote the source to CloudKit (`uploadedSources`);
    /// otherwise the delete is local only (a never-uploaded or local-only source, e.g. one with no http(s) server).
    /// With sync OFF the delete is local only: nothing is uploaded or queued (D3). A strictly newer LIVE cloud
    /// record (live or already known to the outbox) cancels the tombstone.
    public func remove(sourceID: SourceID, source: Source? = nil) async throws -> RemoveOutcome {
        let mine = bump(sourceID)
        let token = await acquire(sourceID)
        defer { release(sourceID, token) }
        guard !Task.isCancelled else { return .aborted }
        let enabled = await isSyncEnabled()
        guard fence[sourceID] == mine else { return .aborted }
        let pair = current[sourceID]
        let tombstone = enabled && uploaded.contains(sourceID)
        // The source is being deleted: a queued LIVE record (never confirmed in the cloud) must not upload after
        // the delete, on this path or the local-only one. A confirmed earlier upload is covered by the tombstone.
        await outbox.dropLive(sourceID: sourceID)
        dirty.remove(sourceID)
        guard fence[sourceID] == mine else { return .aborted }
        try await local.setSourceSecrets(nil, for: sourceID)
        guard fence[sourceID] == mine else { binding.invalidate(sourceID); return .deletedLocalOnly }
        binding.remove(sourceID)
        current[sourceID] = nil
        guard tombstone else { return .deletedLocalOnly }
        let stamp = await nextStamp()
        guard fence[sourceID] == mine else { return .deletedLocalOnly }
        localIntent[sourceID] = max(localIntent[sourceID] ?? stamp, stamp)
        await outbox.enqueue(.tombstone(sourceID: sourceID, configStamps: pair, stamp: stamp))
        let result = await absorb(outbox.flush())
        return result.cancelledTombstones.contains(sourceID) ? .deletedTombstoneCancelled : .deletedAndTombstoned
    }

    public func flush() async -> SecretsFlushResult {
        guard await isSyncEnabled() else { return SecretsFlushResult() }
        return await absorb(outbox.flush())
    }

    /// Confirmed uploads are the only uploads that move the watermark; a confirmed LIVE upload is the upload proof.
    private func absorb(_ result: SecretsFlushResult) -> SecretsFlushResult {
        for (id, stamp) in result.confirmed {
            applied[id] = max(applied[id] ?? stamp, stamp)
            if result.confirmedTombstones.contains(id) { uploaded.remove(id) } else { uploaded.insert(id) }
            // The newest local intent is now in the cloud: nothing unpublished is left to protect.
            if stamp >= (localIntent[id] ?? stamp) { dirty.remove(id) }
        }
        // Our record lost to a strictly newer cloud record: the local edit is not going to win, so the winner must
        // be received (it then discards ours); holding it back would wait forever.
        for winner in result.superseded { dirty.remove(winner.sourceID) }
        return result
    }

    // MARK: Download

    /// Applies downloaded records against the metadata snapshot `kvs` (by source) and the sources with an
    /// explicit KVS tombstone. Each record is processed under its source's lock and fenced by ITS source only: a
    /// local change of that source since the call began makes that record `.ignored`; other sources proceed.
    public func receive(
        _ records: [SecretRecord], kvs: [SourceID: SourceSyncRecord], kvsTombstones: Set<SourceID> = [],
        applyConnection: ConnectionApplier
    ) async throws -> [SourceID: ReceiveOutcome] {
        var outcomes: [SourceID: ReceiveOutcome] = [:]
        let captured = fence
        for record in records {
            let id = record.sourceID
            guard await isSyncEnabled() else {
                outcomes[id] = .syncOff
                continue
            }
            outcomes[id] = await process(
                record, pair: kvs[id].map(ConfigStamps.init), kvs: kvs[id], tombstoned: kvsTombstones.contains(id),
                fenceAtStart: captured[id], applyConnection: applyConnection)
        }
        return outcomes
    }

    private func process(
        _ record: SecretRecord, pair: ConfigStamps?, kvs: SourceSyncRecord?, tombstoned: Bool, fenceAtStart: Int?,
        applyConnection: ConnectionApplier
    ) async -> ReceiveOutcome {
        let id = record.sourceID
        let token = await acquire(id)
        defer { release(id, token) }
        // After the lock, before any mutation: cancellation, consent, cancellation again (consent is an await),
        // then the source's fence.
        guard !Task.isCancelled else { return .ignored }
        guard await isSyncEnabled() else { return .syncOff }
        guard !Task.isCancelled else { return .ignored }
        let fresh = { [unowned self] in self.fence[id] == fenceAtStart && self.current[id] == pair }
        guard fresh() else { return .ignored }
        // An unpublished local edit outranks anything incoming: hold (not adopted, not dropped) until the next
        // confirmed upload; the coordinator re-delivers held records after it.
        guard !dirty.contains(id) else { return .held(.localEditPending) }
        let floor = [applied[id], localIntent[id]].compactMap { $0 }.max()
        var decision = SecretApplier.decide(record: record, kvs: kvs, kvsTombstoned: tombstoned, applied: floor)
        // A replay of exactly the last confirmed record binds again when the binding is not satisfied.
        if decision == .fillOnly, let last = applied[id], record.stamp == last, floor == last,
           !binding.mayRequest(sourceID: id) {
            decision = .apply
        }
        switch decision {
        case .ignore: return .ignored
        case .hold(let reason): return .held(reason)
        case .remove: return await commitRemoval(record, fresh: fresh)
        case .apply: return await commitApply(record, fresh: fresh, applyConnection: applyConnection)
        case .fillOnly: return await commitFill(record, fresh: fresh, applyConnection: applyConnection)
        }
    }

    // Every commit checks `fresh` before and after each mutation. Stale with zero writes: touch nothing, `.ignored`.
    // Stale after the Keychain write: invalidate the binding, no restore, `.ignored`. The binding and watermark
    // commit is synchronous after the last check; queued losers are discarded only after it.

    private func commitApply(_ record: SecretRecord, fresh: () -> Bool, applyConnection: ConnectionApplier) async -> ReceiveOutcome {
        let id = record.sourceID
        guard let payload = record.payload, let stamps = record.configStamps else { return .failed }
        let prior: SourceSecrets?
        do { prior = try await local.sourceSecrets(id) } catch { return fresh() ? .failed : .ignored }
        // Before the first mutation, after the await: cancelled, stale, or beaten by a newer confirmed record
        // while we waited (an older record never overwrites a newer watermark) = zero mutations.
        guard !Task.isCancelled, fresh(), record.stamp >= (applied[id] ?? record.stamp) else { return .ignored }
        do { try await local.setSourceSecrets(payload.secrets, for: id) } catch {
            guard fresh() else { binding.invalidate(id); return .ignored }
            return .failed
        }
        guard fresh() else { binding.invalidate(id); return .ignored }
        let accepted: Bool?
        if Task.isCancelled {
            accepted = nil  // cancelled after the write: do not touch the connection; roll the secrets back below
        } else {
            do { accepted = try await applyConnection(id, payload, .adopt) } catch { accepted = nil }
        }
        guard fresh() else { binding.invalidate(id); return .ignored }
        guard accepted == true else {
            do { try await local.setSourceSecrets(prior, for: id) } catch {
                binding.invalidate(id)  // credentials unknown: block requests
                return fresh() ? .failed : .ignored
            }
            guard fresh() else { binding.invalidate(id); return .ignored }
            return accepted == false ? .declined : .failed
        }
        binding.setCredential(stamps.revision, for: id)
        applied[id] = max(applied[id] ?? record.stamp, record.stamp)  // max-monotonic: never downgraded
        await outbox.discard(sourceID: id, supersededBy: record.stamp)
        return .applied(supplements: payload)
    }

    private func commitFill(_ record: SecretRecord, fresh: () -> Bool, applyConnection: ConnectionApplier) async -> ReceiveOutcome {
        guard let payload = record.payload, payload.serverURL != nil || payload.username != nil else { return .ignored }
        guard !Task.isCancelled, fresh() else { return .ignored }  // the applier is the mutation
        let accepted: Bool
        do { accepted = try await applyConnection(record.sourceID, payload, .fillMissing) } catch {
            return fresh() ? .failed : .ignored
        }
        guard fresh() else { return .ignored }
        return accepted ? .filled(supplements: payload) : .declined
    }

    private func commitRemoval(_ record: SecretRecord, fresh: () -> Bool) async -> ReceiveOutcome {
        let id = record.sourceID
        guard !Task.isCancelled, fresh(), record.stamp >= (applied[id] ?? record.stamp) else { return .ignored }
        do { try await local.setSourceSecrets(nil, for: id) } catch {
            guard fresh() else { binding.invalidate(id); return .ignored }
            return .failed
        }
        guard fresh() else { binding.invalidate(id); return .ignored }
        binding.setCredential(nil, for: id)
        applied[id] = max(applied[id] ?? record.stamp, record.stamp)  // max-monotonic: never downgraded
        await outbox.discard(sourceID: id, supersededBy: record.stamp)
        return .removed
    }

    // MARK: Fences and locks

    /// Records an explicit local change of `id`; returns the source's new fence value.
    @discardableResult
    private func bump(_ id: SourceID) -> Int {
        fenceCounter += 1
        fence[id] = fenceCounter
        return fenceCounter
    }

    /// Waits until the source is free, then owns it. Waiters are served in arrival order; ownership is handed
    /// over directly, so nobody can slip in between.
    private func acquire(_ id: SourceID) async -> UUID {
        let token = UUID()
        guard holders[id] != nil else {
            holders[id] = token
            return token
        }
        await withCheckedContinuation { waiters[id, default: []].append((token, $0)) }
        return token
    }

    /// Only the owner's token releases the source.
    private func release(_ id: SourceID, _ token: UUID) {
        guard holders[id] == token else { return }
        guard var queue = waiters[id], !queue.isEmpty else {
            holders[id] = nil
            return
        }
        let next = queue.removeFirst()
        waiters[id] = queue.isEmpty ? nil : queue
        holders[id] = next.token
        next.resume.resume()
    }
}
