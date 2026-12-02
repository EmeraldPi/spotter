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
/// config side current with `setConfig(_:for:)` on EVERY connection-affecting change (including path-only server
/// and email-username edits whose stamps do not move) and whenever the synced metadata changes or is removed; that
/// is the AUTHORITATIVE current pair, and each call issues a new local fencing generation in the binding. A request
/// needs the revisions AND the generations to match. The credential side is satisfied ONLY by (a) explicit local
/// validation, `commitValidated` / `markValidated` (Task 8), or (b) `receive` atomically applying a record whose
/// pair equals the current one. Uploads, held records and retries never satisfy it.
///
/// ### Fences and per-source exclusion
/// Every explicit local change (`setConfig`, `markValidated`, `commitValidated`, `remove`) advances a generation
/// and the source's fence. `receive` captures the generation before its first suspension and processes each record
/// under its source's lock; it checks the generation and the pair before AND after every mutation (Keychain write,
/// connection apply, rollback, outbox discard, binding commit). Once stale it mutates NOTHING more (no restore over
/// newer state) and the remaining records are `.ignored`. `commitValidated`, `markValidated` and `remove` take the
/// same per-source lock (a second caller waits; only the owner's token releases it), so they never interleave with
/// an apply or with each other; while the lock is held `mayRequest` is false. Stamps issued across an await move
/// nothing if the source's fence changed meanwhile.
///
/// ### Watermark discipline
/// `state.appliedStamps` (the CloudKit watermark) moves only for a record confirmed in the cloud (read-back stamp
/// EQUAL to ours) or applied from it. Validation and queued uploads move only `localIntentStamps`, a floor that
/// keeps older records out and is never treated as evidence that synced state exists.
///
/// ### Atomic apply, same-origin path edits (C2)
/// A path-only server edit or an email-username edit leaves the KVS pair unchanged, so the pair alone cannot
/// tell `/old` from `/new`. A record NEWER than the last applied one is therefore applied as a whole: secrets,
/// then the connection (`applyConnection`, with `.adopt`) are written together and rolled back together, and
/// the binding and watermark advance only after both succeed. An older or equal record writes no secrets and
/// only fills missing supplement fields (`.fillMissing`).
///
/// POINTERS for Task 9 (not implemented here): upload a record on EVERY connection-affecting local edit,
/// including path-only server edits and email-username edits whose KVS projection is unchanged; apply the KVS
/// deletion together with a tombstone's removal and pass `kvsTombstones`; pass the `Source` to `remove` and keep
/// the source's pair (`setConfig`) until the removal is done; persist `state` only after `receive` returns; treat
/// `.aborted` outcomes as "a newer local change owns the source". A cancelled tombstone
/// (`RemoveOutcome.deletedTombstoneCancelled`, `SecretsFlushResult.cancelledTombstones`) is final for the secrets;
/// the metadata merge decides whether the source comes back. Local credential commits (Task 8) go through
/// `commitValidated`, so a stale receive can never overwrite them.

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
        /// A newer local change of the source arrived while the record was being stamped: nothing was queued
        /// (the newer change publishes its own record).
        case aborted
    }

    public enum RemoveOutcome: Sendable, Equatable {
        /// Sync ON: local copies removed (both Keychain variants) and a tombstone record uploaded or queued.
        case deletedAndTombstoned
        /// Sync OFF, or a local-only source with no synced state: local delete only; nothing queued.
        case deletedLocalOnly
        /// Local copies removed; the cloud holds a strictly NEWER live record for the source, so the tombstone was
        /// cancelled (dropped, not retried). The metadata merge decides whether the source comes back.
        case deletedTombstoneCancelled
        /// A newer local change of the source arrived before anything was deleted: nothing was done.
        case aborted
    }

    public enum ConnectionApplyMode: Sendable, Equatable {
        /// A newer record: take the whole connection (`SecretPayload.adopting`).
        case adopt
        /// An older or equal record: fill what is missing only (`SecretPayload.filling`).
        case fillMissing
    }

    /// Applies the connection part of a record to the local source (persisting it). Called after the secrets
    /// write and before the binding or watermark move; throwing rolls the secrets back.
    public typealias ConnectionApplier = @Sendable (SourceID, SecretPayload, ConnectionApplyMode) async throws -> Void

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
    private var current: [SourceID: ConfigStamps] = [:]
    /// Advanced by every explicit local change of any source; `receive` captures it and stops on any change.
    private var generation = 0
    /// Per source, advanced by every explicit local change of that source (fences validated commits, uploads,
    /// removals).
    private var fence: [SourceID: Int] = [:]
    /// Per-source mutual exclusion: the owner token of the source's lock, and the waiters in arrival order.
    private var holders: [SourceID: UUID] = [:]
    private var waiters: [SourceID: [(token: UUID, resume: CheckedContinuation<Void, Never>)]] = [:]
    /// Internal test seam: runs inside an apply after the outbox discard and before the final freshness check, so
    /// a test can land a local change in that await window deterministically. Always nil in production.
    private var probeAfterDiscard: (@Sendable () async -> Void)?

    func setProbeAfterDiscard(_ probe: (@Sendable () async -> Void)?) { probeAfterDiscard = probe }

    /// - Parameters:
    ///   - local: this device's secret store (the Keychain; `InMemorySecretStore` in tests).
    ///   - isSyncEnabled: the effective consent (flag and `sync.json` reconciled by the coordinator).
    ///   - nextStamp: issues record stamps from the device's persisted hybrid clock.
    public init(
        local: any SecretStore, transport: any SecretsTransport,
        isSyncEnabled: @escaping @Sendable () async -> Bool, nextStamp: @escaping @Sendable () async -> SyncStamp,
        state: SecretSyncState = SecretSyncState()
    ) {
        self.local = local
        self.transport = transport
        self.outbox = SecretsOutbox(transport: transport)
        self.isSyncEnabled = isSyncEnabled
        self.nextStamp = nextStamp
        self.binding = state.binding
        self.applied = state.appliedStamps
        self.localIntent = state.localIntentStamps
    }

    /// Only committed facts: the binding and watermarks move after a successful apply, never before.
    public var state: SecretSyncState {
        SecretSyncState(binding: binding, appliedStamps: applied, localIntentStamps: localIntent)
    }
    public var pendingUploads: Int { get async { await outbox.pendingCount } }

    /// The gate SourcesStore consults before any provider request (Task 8). False while any secrets operation
    /// holds the source (a receive applying to it, a validated commit, a removal), and whenever the binding's
    /// revisions or fencing generations differ.
    public func mayRequest(sourceID: SourceID) -> Bool {
        holders[sourceID] == nil && binding.mayRequest(sourceID: sourceID)
    }

    /// Records the connection stamps of the source's CURRENT synced metadata (`nil` forgets them). This is the
    /// authoritative pair `receive` re-checks. Call it on EVERY connection-affecting change, including path-only
    /// server edits and email-username edits whose stamps do not move: each call issues a new fencing generation,
    /// so requests stay denied until credentials are committed for it (`commitValidated`, `markValidated` or an
    /// applied record) and any in-flight receive for the source aborts.
    public func setConfig(_ stamps: ConfigStamps?, for id: SourceID) {
        bump(id)
        current[id] = stamps
        binding.setConfig(stamps?.revision, for: id)
    }

    /// Explicit local-validation success for credentials already written by the caller: they now belong to
    /// `stamps`. Waits for any secrets operation on the source. Ignored unless `stamps` is still the current pair.
    /// Returns whether the binding was satisfied. Never moves the watermark.
    @discardableResult
    public func markValidated(_ stamps: ConfigStamps, for id: SourceID) async -> Bool {
        let mine = bump(id)
        let token = await acquire(id)
        defer { release(id, token) }
        guard fence[id] == mine, current[id] == stamps else { return false }
        binding.setCredential(stamps.revision, for: id)
        return true
    }

    /// The local credential commit (Task 8): writes `secrets`, then marks them validated for `stamps`, fenced
    /// against `receive` and other commits. It holds the source's lock, so a receive can neither interleave with
    /// nor follow this write unnoticed (a receive that captured state earlier aborts). Validation never moves the
    /// CloudKit watermark; it records a local intent stamp so older records cannot overwrite it. Returns `false`
    /// (no binding change) if `stamps` is not the current pair, or a newer local change arrived meanwhile.
    public func commitValidated(secrets: SourceSecrets, for id: SourceID, stamps: ConfigStamps) async throws -> Bool {
        let mine = bump(id)
        let token = await acquire(id)
        defer { release(id, token) }
        guard fence[id] == mine, current[id] == stamps else { return false }
        try await local.setSourceSecrets(secrets, for: id)
        guard fence[id] == mine, current[id] == stamps else { return false }
        binding.setCredential(stamps.revision, for: id)
        let stamp = await nextStamp()
        // The floor never moves across a local change that arrived during the stamp await.
        if fence[id] == mine { localIntent[id] = max(localIntent[id] ?? stamp, stamp) }
        return true
    }

    // MARK: Upload

    /// Publishes the source's secrets after a local connection-affecting commit. Never satisfies the binding; the
    /// watermark moves only for a confirmed upload.
    public func publish(secrets: SourceSecrets, source: Source, configStamps: ConfigStamps) async -> PublishOutcome {
        let id = source.id
        let mine = fence[id]
        guard await isSyncEnabled() else { return .skippedSyncOff }
        guard let payload = SecretPayload.make(secrets: secrets, source: source) else { return .skippedLocalOnly }
        let stamp = await nextStamp()
        guard fence[id] == mine else { return .aborted }
        let record = SecretRecord.live(sourceID: id, payload: payload, configStamps: configStamps, stamp: stamp)
        await outbox.enqueue(record)
        localIntent[id] = max(localIntent[id] ?? stamp, stamp)
        let result = await absorb(outbox.flush())
        // Only THIS source's conflict is reported here; other queued records keep their own winners.
        if let winner = result.superseded.first(where: { $0.sourceID == id }) { return .superseded(winner: winner) }
        if result.blocked.contains(id) { return .blocked }
        return result.confirmed[id] == stamp ? .uploaded : .queued
    }

    /// Deletes the source's local secrets (both Keychain variants with sync ON) and tombstones whatever synced
    /// state exists, carrying the source's current connection pair. With sync OFF the delete is local only:
    /// nothing is uploaded or queued (D3). A source whose secrets stay local (`SecretPayload.staysLocal`) is
    /// tombstoned only if some synced state exists for it (a known pair, a CONFIRMED record, or a record in the
    /// cloud); otherwise a tombstone would delete secrets other devices typed themselves. A cloud record strictly
    /// newer than the tombstone and live cancels the tombstone (see `SecretsOutbox`). Pass `source` when known.
    public func remove(sourceID: SourceID, source: Source? = nil) async throws -> RemoveOutcome {
        let mine = bump(sourceID)
        let token = await acquire(sourceID)
        defer { release(sourceID, token) }
        let enabled = await isSyncEnabled()
        guard fence[sourceID] == mine else { return .aborted }
        let pair = current[sourceID]
        let staysLocal = source.map(SecretPayload.staysLocal) ?? false
        var hasSyncedState = pair != nil || applied[sourceID] != nil
        var remote: SecretRecord?
        if enabled, !hasSyncedState, staysLocal {
            remote = (try? await transport.fetch(sourceID)) ?? nil
            hasSyncedState = remote != nil
            guard fence[sourceID] == mine else { return .aborted }
        }
        let tombstone = enabled && (hasSyncedState || !staysLocal)
        try await local.setSourceSecrets(nil, for: sourceID)
        guard fence[sourceID] == mine else { return .deletedLocalOnly }
        binding.remove(sourceID)
        current[sourceID] = nil
        guard tombstone else { return .deletedLocalOnly }
        let stamp = await nextStamp()
        guard fence[sourceID] == mine else { return .deletedLocalOnly }
        if let remote, !remote.isDeleted, remote.stamp > stamp { return .deletedTombstoneCancelled }
        localIntent[sourceID] = max(localIntent[sourceID] ?? stamp, stamp)
        await outbox.enqueue(.tombstone(sourceID: sourceID, configStamps: pair, stamp: stamp))
        let result = await absorb(outbox.flush())
        return result.cancelledTombstones.contains(sourceID) ? .deletedTombstoneCancelled : .deletedAndTombstoned
    }

    public func flush() async -> SecretsFlushResult {
        guard await isSyncEnabled() else { return SecretsFlushResult() }
        return await absorb(outbox.flush())
    }

    /// Confirmed uploads are the only uploads that move the watermark.
    private func absorb(_ result: SecretsFlushResult) -> SecretsFlushResult {
        for (id, stamp) in result.confirmed { applied[id] = max(applied[id] ?? stamp, stamp) }
        return result
    }

    // MARK: Download

    /// Applies downloaded records against the metadata snapshot `kvs` (by source) and the sources with an
    /// explicit KVS tombstone. `setConfig` must have been called with the same pairs. Each record is processed
    /// under its source's lock (a concurrent receive, validated commit or removal of the same source waits). Any
    /// local change (see the type documentation) ends the whole receive with zero further mutations: remaining
    /// records are `.ignored`.
    public func receive(
        _ records: [SecretRecord], kvs: [SourceID: SourceSyncRecord], kvsTombstones: Set<SourceID> = [],
        applyConnection: ConnectionApplier? = nil
    ) async throws -> [SourceID: ReceiveOutcome] {
        var outcomes: [SourceID: ReceiveOutcome] = [:]
        let gen = generation
        for (index, record) in records.enumerated() {
            let id = record.sourceID
            let enabled = await isSyncEnabled()
            let outcome: ReceiveOutcome?
            if generation != gen {
                outcome = nil
            } else if !enabled {
                outcome = .syncOff
            } else {
                outcome = await process(
                    record, pair: kvs[id].map(ConfigStamps.init), kvs: kvs[id], tombstoned: kvsTombstones.contains(id),
                    gen: gen, applyConnection: applyConnection)
            }
            guard let outcome else {
                for rest in records[index...] where outcomes[rest.sourceID] == nil { outcomes[rest.sourceID] = .ignored }
                return outcomes
            }
            outcomes[id] = outcome
        }
        return outcomes
    }

    /// One record under its source's lock. `nil` = the generation changed: abort the whole receive.
    private func process(
        _ record: SecretRecord, pair: ConfigStamps?, kvs: SourceSyncRecord?, tombstoned: Bool, gen: Int,
        applyConnection: ConnectionApplier?
    ) async -> ReceiveOutcome? {
        let id = record.sourceID
        let token = await acquire(id)
        defer { release(id, token) }
        guard generation == gen else { return nil }
        guard current[id] == pair else { return .ignored }
        let fresh = { [unowned self] in self.generation == gen && self.current[id] == pair }
        let floor = [applied[id], localIntent[id]].compactMap { $0 }.max()
        switch SecretApplier.decide(record: record, kvs: kvs, kvsTombstoned: tombstoned, applied: floor) {
        case .ignore: return .ignored
        case .hold(let reason): return .held(reason)
        case .remove: return await commitRemoval(record, fresh: fresh)
        case .apply: return await commitApply(record, fresh: fresh, applyConnection: applyConnection)
        case .fillOnly: return await commitFill(record, fresh: fresh, applyConnection: applyConnection)
        }
    }

    // Every commit checks `fresh` before and after each mutation and returns `nil` once it is false: from then on
    // it mutates NOTHING (no restore over newer state, no binding, watermark or queue touch). The final binding and
    // watermark commit is synchronous after the last check, so a success is never reported for stale state.

    private func commitApply(_ record: SecretRecord, fresh: () -> Bool, applyConnection: ConnectionApplier?) async -> ReceiveOutcome? {
        let id = record.sourceID
        guard let payload = record.payload, let stamps = record.configStamps else { return .failed }
        guard fresh() else { return nil }
        let prior: SourceSecrets?
        do { prior = try await local.sourceSecrets(id) } catch { return fresh() ? .failed : nil }
        guard fresh() else { return nil }
        do { try await local.setSourceSecrets(payload.secrets, for: id) } catch { return fresh() ? .failed : nil }
        guard fresh() else { return nil }
        do {
            try await applyConnection?(id, payload, .adopt)
        } catch {
            guard fresh() else { return nil }
            do { try await local.setSourceSecrets(prior, for: id) } catch {
                guard fresh() else { return nil }
                binding.setCredential(nil, for: id)  // credentials unknown: block requests
                return .failed
            }
            return fresh() ? .failed : nil
        }
        guard fresh() else { return nil }
        await outbox.discard(sourceID: id, supersededBy: record.stamp)
        await probeAfterDiscard?()
        guard fresh() else { return nil }
        binding.setCredential(stamps.revision, for: id)
        applied[id] = record.stamp
        return .applied(supplements: payload)
    }

    private func commitFill(_ record: SecretRecord, fresh: () -> Bool, applyConnection: ConnectionApplier?) async -> ReceiveOutcome? {
        guard let payload = record.payload, payload.serverURL != nil || payload.username != nil else { return .ignored }
        guard fresh() else { return nil }
        do { try await applyConnection?(record.sourceID, payload, .fillMissing) } catch { return fresh() ? .failed : nil }
        return fresh() ? .filled(supplements: payload) : nil
    }

    private func commitRemoval(_ record: SecretRecord, fresh: () -> Bool) async -> ReceiveOutcome? {
        let id = record.sourceID
        guard fresh() else { return nil }
        do { try await local.setSourceSecrets(nil, for: id) } catch { return fresh() ? .failed : nil }
        guard fresh() else { return nil }
        await outbox.discard(sourceID: id, supersededBy: record.stamp)
        guard fresh() else { return nil }
        binding.setCredential(nil, for: id)
        applied[id] = record.stamp
        return .removed
    }

    // MARK: Fences and locks

    /// Records an explicit local change of `id`; returns the source's new fence value.
    @discardableResult
    private func bump(_ id: SourceID) -> Int {
        generation += 1
        fence[id] = generation
        return generation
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
