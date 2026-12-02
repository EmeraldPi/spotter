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
/// `receive` takes a snapshot of the metadata (`kvs`), so it re-reads the authoritative pair after every
/// suspension and proceeds only while it still equals the snapshot's; a `setConfig` that lands mid-flight wins
/// and the record is dropped with the binding untouched.
///
/// ### Atomic apply, same-origin path edits (C2)
/// A path-only server edit or an email-username edit leaves the KVS pair unchanged, so the pair alone cannot
/// tell `/old` from `/new`. A record NEWER than the last applied one is therefore applied as a whole: secrets,
/// then the connection (`applyConnection`, with `.adopt`) are written together and rolled back together, and
/// the binding and watermark advance only after both succeed. An older or equal record writes no secrets and
/// only fills missing supplement fields (`.fillMissing`).
///
/// POINTER for Task 9 (not implemented here): upload a record on EVERY connection-affecting local edit, including
/// path-only server edits and email-username edits whose KVS projection is unchanged, and apply the KVS
/// deletion together with a tombstone's removal. Persist `state` only after `receive` returns.

public actor SecretSyncService {
    public enum PublishOutcome: Sendable, Equatable {
        case skippedSyncOff
        /// The source's connection cannot be represented in KVS (Xtream without an http(s) server); it stays
        /// fully local, nothing is uploaded or queued.
        case skippedLocalOnly
        case uploaded
        /// Recorded locally; the transport is unavailable, the record waits in the outbox.
        case queued
        /// The server already held a strictly newer record: nothing of ours was written. The caller gets the
        /// winning record and should apply it with `receive` (the local watermark was not advanced).
        case superseded(winner: SecretRecord)
        /// The server's record for this source is unreadable and was kept; ours stays queued.
        case blocked
    }

    public enum RemoveOutcome: Sendable, Equatable {
        /// Sync ON: local copies removed (both Keychain variants) and a tombstone record uploaded or queued.
        case deletedAndTombstoned
        /// Sync OFF: local delete only; no transport call, nothing queued.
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

    /// The gate SourcesStore consults before any provider request (Task 8).
    public func mayRequest(sourceID: SourceID) -> Bool { binding.mayRequest(sourceID: sourceID) }

    /// Records the connection stamps of the source's CURRENT synced metadata (`nil` forgets them). This is the
    /// authoritative pair `receive` re-checks after every suspension.
    public func setConfig(_ stamps: ConfigStamps?, for id: SourceID) {
        current[id] = stamps
        binding.setConfig(stamps?.revision, for: id)
    }

    /// Explicit local-validation success (the user entered credentials and a request succeeded, or the local
    /// commit wrote them): the stored credentials now belong to `stamps`. Ignored unless `stamps` is still the
    /// current pair. Returns whether the binding was satisfied.
    @discardableResult
    public func markValidated(_ stamps: ConfigStamps, for id: SourceID) -> Bool {
        guard current[id] == stamps else { return false }
        binding.setCredential(stamps.revision, for: id)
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
        if let winner = result.superseded.first(where: { $0.sourceID == source.id }) { return .superseded(winner: winner) }
        if result.blocked.contains(source.id) { return .blocked }
        // Local intent is newer than anything applied so far, queued or not.
        applied[source.id] = max(applied[source.id] ?? stamp, stamp)
        return result.unavailable ? .queued : .uploaded
    }

    /// Deletes the source's local secrets and, with sync ON, tombstones the cloud record, carrying the source's
    /// current connection pair. With sync OFF the delete is local only: nothing is uploaded or queued (D3).
    /// Pass `source` when known: a source whose secrets stay local (`SecretPayload.staysLocal`) never had a
    /// record, so no tombstone is written for it (it would delete the secrets other devices typed themselves).
    public func remove(sourceID: SourceID, source: Source? = nil) async throws -> RemoveOutcome {
        let enabled = await isSyncEnabled() && !(source.map(SecretPayload.staysLocal) ?? false)
        let pair = current[sourceID]
        try await local.setSourceSecrets(nil, for: sourceID)
        binding.remove(sourceID)
        current[sourceID] = nil
        guard enabled else { return .deletedLocalOnly }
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

    /// Applies downloaded records against the metadata snapshot `kvs` (by source). `setConfig` must have been
    /// called with the same pair; a record whose snapshot no longer equals the authoritative pair is ignored.
    public func receive(
        _ records: [SecretRecord], kvs: [SourceID: SourceSyncRecord], applyConnection: ConnectionApplier? = nil
    ) async throws -> [SourceID: ReceiveOutcome] {
        var outcomes: [SourceID: ReceiveOutcome] = [:]
        for record in records {
            let id = record.sourceID
            guard await isSyncEnabled() else {
                outcomes[id] = .syncOff
                continue
            }
            let snapshot = kvs[id]
            let pair = snapshot.map(ConfigStamps.init)
            func stillCurrent() -> Bool { current[id] == pair }
            guard stillCurrent() else {
                outcomes[id] = .ignored
                continue
            }
            switch SecretApplier.decide(record: record, kvs: snapshot, applied: applied[id]) {
            case .ignore:
                outcomes[id] = .ignored
            case .hold(let reason):
                outcomes[id] = .held(reason)
            case .remove:
                outcomes[id] = await commitRemoval(record, stillCurrent: stillCurrent)
            case .apply:
                guard let payload = record.payload, let stamps = record.configStamps else {
                    outcomes[id] = .failed
                    continue
                }
                outcomes[id] = await commitApply(
                    record, payload, stamps, stillCurrent: stillCurrent, applyConnection: applyConnection)
            case .fillOnly:
                guard let payload = record.payload else {
                    outcomes[id] = .ignored
                    continue
                }
                guard payload.serverURL != nil || payload.username != nil else {
                    outcomes[id] = .ignored
                    continue
                }
                do {
                    try await applyConnection?(id, payload, .fillMissing)
                    outcomes[id] = .filled(supplements: payload)
                } catch {
                    outcomes[id] = .failed
                }
            }
        }
        return outcomes
    }

    private func commitApply(
        _ record: SecretRecord, _ payload: SecretPayload, _ stamps: ConfigStamps,
        stillCurrent: () -> Bool, applyConnection: ConnectionApplier?
    ) async -> ReceiveOutcome {
        let id = record.sourceID
        let prior: SourceSecrets?
        do { prior = try await local.sourceSecrets(id) } catch { return .failed }
        guard stillCurrent() else { return .ignored }
        do {
            try await local.setSourceSecrets(payload.secrets, for: id)
        } catch {
            return .failed
        }
        do {
            try await applyConnection?(id, payload, .adopt)
        } catch {
            await restore(prior, for: id)
            return .failed
        }
        // A newer pair landed while writing: the credentials no longer belong to the current connection.
        guard stillCurrent() else {
            await restore(prior, for: id)
            return .ignored
        }
        binding.setCredential(stamps.revision, for: id)
        applied[id] = record.stamp
        return .applied(supplements: payload)
    }

    private func commitRemoval(_ record: SecretRecord, stillCurrent: () -> Bool) async -> ReceiveOutcome {
        let id = record.sourceID
        let prior: SourceSecrets?
        do { prior = try await local.sourceSecrets(id) } catch { return .failed }
        guard stillCurrent() else { return .ignored }
        do { try await local.setSourceSecrets(nil, for: id) } catch { return .failed }
        guard stillCurrent() else {
            await restore(prior, for: id)
            return .ignored
        }
        binding.setCredential(nil, for: id)
        applied[id] = record.stamp
        return .removed
    }

    /// Puts the previous secrets back. If even that fails the credentials are unknown: block requests.
    private func restore(_ prior: SourceSecrets?, for id: SourceID) async {
        do { try await local.setSourceSecrets(prior, for: id) } catch { binding.setCredential(nil, for: id) }
    }
}
