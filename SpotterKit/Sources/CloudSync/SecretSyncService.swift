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
/// config side current with `setConfig(_:for:)` whenever the synced metadata of a source changes (or is
/// removed); that is the AUTHORITATIVE current pair. The credential side is satisfied ONLY by (a) explicit local
/// validation success, `markValidated(_:for:)` (Task 8), or (b) `receive` atomically applying a record whose
/// pair equals the current one. Uploads, held records and retries never satisfy it.
///
/// ### Generation fence
/// `receive` takes a snapshot of the metadata (`kvs`). Every explicit local change (`setConfig`, `markValidated`,
/// `commitValidated`, `remove`) advances a generation. `receive` captures it before its first suspension and
/// checks it before EVERY mutation (Keychain write, connection apply, binding commit, restore) and after EVERY
/// await; on a mismatch the WHOLE receive stops with no further mutation (no partial write, no restore, no
/// binding touch) and the remaining records are `.ignored` (retried later). While a receive is applying a
/// record, or a local validated write is in flight, `mayRequest` is false for that source, so a request can
/// never see a password and an endpoint mid-swap.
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
/// the source's pair (`setConfig`) until the removal is done; persist `state` only after `receive` returns.
/// Local credential commits (Task 8) go through `commitValidated`, so a stale receive can never overwrite them.

public actor SecretSyncService {
    public enum PublishOutcome: Sendable, Equatable {
        case skippedSyncOff
        /// An Xtream source with no http(s) server: its secrets stay local, nothing is uploaded or queued.
        case skippedLocalOnly
        case uploaded
        /// Recorded locally; the transport is unavailable or the stored record is not confirmed yet, the record
        /// waits in the outbox.
        case queued
        /// The server already held a strictly newer record: nothing of ours was written, our record stays
        /// queued and the winner is returned (apply it with `receive`, which then discards ours). The local
        /// watermark was not advanced.
        case superseded(winner: SecretRecord)
        /// The server's record for this source is unreadable and was kept; ours stays queued.
        case blocked
    }

    public enum RemoveOutcome: Sendable, Equatable {
        /// Sync ON: local copies removed (both Keychain variants) and a tombstone record uploaded or queued.
        case deletedAndTombstoned
        /// Sync OFF, or a local-only source with no synced state: local delete only; nothing queued.
        case deletedLocalOnly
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
    private var applied: [SourceID: SyncStamp]
    private var current: [SourceID: ConfigStamps] = [:]
    private var generation = 0
    private var applying: Set<SourceID> = []
    private var localWriting: Set<SourceID> = []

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
    }

    /// Only committed facts: the binding and watermarks move after a successful apply, never before.
    public var state: SecretSyncState { SecretSyncState(binding: binding, appliedStamps: applied) }
    public var pendingUploads: Int { get async { await outbox.pendingCount } }

    /// The gate SourcesStore consults before any provider request (Task 8). False while a receive is applying
    /// to the source or a local validated write is in flight.
    public func mayRequest(sourceID: SourceID) -> Bool {
        !applying.contains(sourceID) && !localWriting.contains(sourceID) && binding.mayRequest(sourceID: sourceID)
    }

    /// Records the connection stamps of the source's CURRENT synced metadata (`nil` forgets them). This is the
    /// authoritative pair `receive` re-checks.
    public func setConfig(_ stamps: ConfigStamps?, for id: SourceID) {
        generation += 1
        current[id] = stamps
        binding.setConfig(stamps?.revision, for: id)
    }

    /// Explicit local-validation success for credentials already written by the caller: they now belong to
    /// `stamps`. Ignored unless `stamps` is still the current pair. Returns whether the binding was satisfied.
    @discardableResult
    public func markValidated(_ stamps: ConfigStamps, for id: SourceID) -> Bool {
        generation += 1
        guard current[id] == stamps else { return false }
        binding.setCredential(stamps.revision, for: id)
        return true
    }

    /// The local credential commit (Task 8): writes `secrets`, then marks them validated for `stamps`, fenced
    /// against `receive`. It waits for an in-flight receive-apply of the same source, so a stale remote record can
    /// neither interleave with nor follow this write, and it moves the watermark so older records never
    /// overwrite it. Returns `false` (writing nothing) if `stamps` is not the current pair.
    public func commitValidated(secrets: SourceSecrets, for id: SourceID, stamps: ConfigStamps) async throws -> Bool {
        generation += 1
        while applying.contains(id) { await Task.yield() }
        guard current[id] == stamps else { return false }
        localWriting.insert(id)
        defer { localWriting.remove(id) }
        try await local.setSourceSecrets(secrets, for: id)
        generation += 1
        guard current[id] == stamps else { return false }
        binding.setCredential(stamps.revision, for: id)
        let stamp = await nextStamp()
        applied[id] = max(applied[id] ?? stamp, stamp)
        return true
    }

    // MARK: Upload

    /// Publishes the source's secrets after a local connection-affecting commit. Never satisfies the binding.
    public func publish(secrets: SourceSecrets, source: Source, configStamps: ConfigStamps) async -> PublishOutcome {
        guard await isSyncEnabled() else { return .skippedSyncOff }
        guard let payload = SecretPayload.make(secrets: secrets, source: source) else { return .skippedLocalOnly }
        let stamp = await nextStamp()
        let record = SecretRecord.live(sourceID: source.id, payload: payload, configStamps: configStamps, stamp: stamp)
        await outbox.enqueue(record)
        let result = await outbox.flush()
        // Only THIS source's conflict is reported here; other queued records keep their own winners.
        if let winner = result.superseded.first(where: { $0.sourceID == source.id }) { return .superseded(winner: winner) }
        if result.blocked.contains(source.id) { return .blocked }
        // Local intent is newer than anything applied so far, queued or not.
        applied[source.id] = max(applied[source.id] ?? stamp, stamp)
        return result.unavailable || result.unconfirmed.contains(source.id) ? .queued : .uploaded
    }

    /// Deletes the source's local secrets (both Keychain variants with sync ON) and tombstones whatever synced
    /// state exists, carrying the source's current connection pair. With sync OFF the delete is local only:
    /// nothing is uploaded or queued (D3). A source whose secrets stay local (`SecretPayload.staysLocal`) is
    /// tombstoned only if some synced state exists for it (a known pair, an applied record, or a record in the
    /// cloud); otherwise a tombstone would delete secrets other devices typed themselves. Pass `source` when known.
    public func remove(sourceID: SourceID, source: Source? = nil) async throws -> RemoveOutcome {
        generation += 1
        let enabled = await isSyncEnabled()
        let pair = current[sourceID]
        var hasSyncedState = pair != nil || applied[sourceID] != nil
        if enabled, !hasSyncedState, source.map(SecretPayload.staysLocal) ?? false {
            hasSyncedState = ((try? await transport.fetch(sourceID)) ?? nil) != nil
        }
        let tombstone = enabled && (hasSyncedState || !(source.map(SecretPayload.staysLocal) ?? false))
        try await local.setSourceSecrets(nil, for: sourceID)
        generation += 1
        binding.remove(sourceID)
        current[sourceID] = nil
        guard tombstone else { return .deletedLocalOnly }
        let stamp = await nextStamp()
        applied[sourceID] = stamp
        await outbox.enqueue(.tombstone(sourceID: sourceID, configStamps: pair, stamp: stamp))
        _ = await outbox.flush()
        return .deletedAndTombstoned
    }

    public func flush() async -> SecretsFlushResult {
        guard await isSyncEnabled() else { return SecretsFlushResult() }
        return await outbox.flush()
    }

    // MARK: Download

    /// Applies downloaded records against the metadata snapshot `kvs` (by source) and the sources with an
    /// explicit KVS tombstone. `setConfig` must have been called with the same pairs. Any change of the
    /// generation (see the type documentation) ends the whole receive: remaining records are `.ignored`.
    public func receive(
        _ records: [SecretRecord], kvs: [SourceID: SourceSyncRecord], kvsTombstones: Set<SourceID> = [],
        applyConnection: ConnectionApplier? = nil
    ) async throws -> [SourceID: ReceiveOutcome] {
        var outcomes: [SourceID: ReceiveOutcome] = [:]
        let gen = generation
        for (index, record) in records.enumerated() {
            let id = record.sourceID
            func abort() {
                for rest in records[index...] where outcomes[rest.sourceID] == nil { outcomes[rest.sourceID] = .ignored }
            }
            let enabled = await isSyncEnabled()
            guard generation == gen else { abort(); return outcomes }
            guard enabled else {
                outcomes[id] = .syncOff
                continue
            }
            let snapshot = kvs[id]
            let pair = snapshot.map(ConfigStamps.init)
            guard current[id] == pair, !localWriting.contains(id) else {
                outcomes[id] = .ignored
                continue
            }
            let decision = SecretApplier.decide(
                record: record, kvs: snapshot, kvsTombstoned: kvsTombstones.contains(id), applied: applied[id])
            let outcome: ReceiveOutcome?
            switch decision {
            case .ignore: outcome = .ignored
            case .hold(let reason): outcome = .held(reason)
            case .remove: outcome = await commitRemoval(record, gen: gen)
            case .apply: outcome = await commitApply(record, gen: gen, applyConnection: applyConnection)
            case .fillOnly: outcome = await commitFill(record, gen: gen, applyConnection: applyConnection)
            }
            guard let outcome else { abort(); return outcomes }
            outcomes[id] = outcome
        }
        return outcomes
    }

    /// Each commit returns `nil` when the generation changed: the caller aborts the whole receive.
    private func commitApply(_ record: SecretRecord, gen: Int, applyConnection: ConnectionApplier?) async -> ReceiveOutcome? {
        let id = record.sourceID
        guard let payload = record.payload, let stamps = record.configStamps else { return .failed }
        applying.insert(id)  // requests are denied from here until the connection part is applied or we abort
        defer { applying.remove(id) }
        let prior: SourceSecrets?
        do { prior = try await local.sourceSecrets(id) } catch { return generation == gen ? .failed : nil }
        guard generation == gen else { return nil }
        do { try await local.setSourceSecrets(payload.secrets, for: id) } catch { return generation == gen ? .failed : nil }
        guard generation == gen else { return nil }  // newer local state: no restore over it
        do {
            try await applyConnection?(id, payload, .adopt)
        } catch {
            guard generation == gen else { return nil }
            await restore(prior, for: id)
            return .failed
        }
        guard generation == gen else { return nil }
        binding.setCredential(stamps.revision, for: id)
        applied[id] = record.stamp
        await outbox.discard(sourceID: id, supersededBy: record.stamp)
        return .applied(supplements: payload)
    }

    private func commitFill(_ record: SecretRecord, gen: Int, applyConnection: ConnectionApplier?) async -> ReceiveOutcome? {
        guard let payload = record.payload, payload.serverURL != nil || payload.username != nil else { return .ignored }
        guard generation == gen else { return nil }
        do { try await applyConnection?(record.sourceID, payload, .fillMissing) } catch {
            return generation == gen ? .failed : nil
        }
        return generation == gen ? .filled(supplements: payload) : nil
    }

    private func commitRemoval(_ record: SecretRecord, gen: Int) async -> ReceiveOutcome? {
        let id = record.sourceID
        applying.insert(id)
        defer { applying.remove(id) }
        guard generation == gen else { return nil }
        do { try await local.setSourceSecrets(nil, for: id) } catch { return generation == gen ? .failed : nil }
        guard generation == gen else { return nil }
        binding.setCredential(nil, for: id)
        applied[id] = record.stamp
        await outbox.discard(sourceID: id, supersededBy: record.stamp)
        return .removed
    }

    /// Puts the previous secrets back (only called while the generation is unchanged). If even that fails the
    /// credentials are unknown: block requests.
    private func restore(_ prior: SourceSecrets?, for id: SourceID) async {
        do { try await local.setSourceSecrets(prior, for: id) } catch { binding.setCredential(nil, for: id) }
    }
}
