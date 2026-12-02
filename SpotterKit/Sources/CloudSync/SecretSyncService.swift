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
/// removed). Secrets written by `receive` set the credential side to the revision they were written for.
public actor SecretSyncService {
    public enum PublishOutcome: Sendable, Equatable {
        case skippedSyncOff
        case uploaded
        /// Recorded locally; the transport is unavailable, the record waits in the outbox.
        case queued
    }

    public enum RemoveOutcome: Sendable, Equatable {
        /// Sync ON: local copies removed (both Keychain variants) and a tombstone record uploaded or queued.
        case deletedAndTombstoned
        /// Sync OFF: local delete only; no transport call, nothing queued.
        case deletedLocalOnly
    }

    public enum ReceiveOutcome: Sendable, Equatable {
        /// Secrets written to the local Keychain. `supplements` carries the optional full server URL / username
        /// to fill into the local source with `SecretPayload.filling(_:)` (fill-only, never overwrite).
        case applied(supplements: SecretPayload)
        case removed
        /// "Needs login": nothing written, retried later.
        case held(SecretHoldReason)
        case ignored
        case syncOff
        /// The Keychain write failed; nothing recorded, retried later.
        case failed
    }

    private let local: any SecretStore
    private let transport: any SecretsTransport
    private let outbox: SecretsOutbox
    private let isSyncEnabled: @Sendable () async -> Bool
    private let nextStamp: @Sendable () async -> SyncStamp
    private var binding: CredentialBinding
    private var applied: [SourceID: SyncStamp]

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

    public var state: SecretSyncState { SecretSyncState(binding: binding, appliedStamps: applied) }
    public var pendingUploads: Int { get async { await outbox.pendingCount } }

    /// The gate SourcesStore consults before any provider request (Task 8).
    public func mayRequest(sourceID: SourceID) -> Bool { binding.mayRequest(sourceID: sourceID) }

    /// Records the connection stamps of the source's CURRENT synced metadata (`nil` forgets them).
    public func setConfig(_ stamps: ConfigStamps?, for id: SourceID) {
        binding.setConfig(stamps?.revision, for: id)
    }

    // MARK: Upload

    /// Publishes the source's secrets after a local commit. `configStamps` are the CURRENT metadata stamps the
    /// credentials belong to. Sets both sides of the local binding (the user just supplied them together).
    public func publish(secrets: SourceSecrets, source: Source, configStamps: ConfigStamps) async -> PublishOutcome {
        guard await isSyncEnabled() else { return .skippedSyncOff }
        let stamp = await nextStamp()
        let record = SecretRecord.live(
            sourceID: source.id, payload: .make(secrets: secrets, source: source), configStamps: configStamps,
            stamp: stamp)
        applied[source.id] = stamp
        binding.setConfig(configStamps.revision, for: source.id)
        binding.setCredential(configStamps.revision, for: source.id)
        await outbox.enqueue(record)
        return await outbox.flush().unavailable ? .queued : .uploaded
    }

    /// Deletes the source's local secrets and, with sync ON, tombstones the cloud record. With sync OFF the
    /// delete is local only: nothing is uploaded or queued, so other devices keep working (D3).
    public func remove(sourceID: SourceID) async throws -> RemoveOutcome {
        let enabled = await isSyncEnabled()
        try await local.setSourceSecrets(nil, for: sourceID)
        binding.remove(sourceID)
        guard enabled else { return .deletedLocalOnly }
        let stamp = await nextStamp()
        applied[sourceID] = stamp
        await outbox.enqueue(.tombstone(sourceID: sourceID, stamp: stamp))
        _ = await outbox.flush()
        return .deletedAndTombstoned
    }

    public func flush() async -> SecretsFlushResult {
        guard await isSyncEnabled() else { return SecretsFlushResult() }
        return await outbox.flush()
    }

    // MARK: Download

    /// Applies downloaded records against the CURRENT synced metadata (`kvs`, by source). Held records (binding
    /// mismatch, metadata not here yet) write nothing and leave the source at "needs login" until a later call
    /// finds the metadata and the credentials in agreement.
    public func receive(_ records: [SecretRecord], kvs: [SourceID: SourceSyncRecord]) async throws -> [SourceID: ReceiveOutcome] {
        var outcomes: [SourceID: ReceiveOutcome] = [:]
        let enabled = await isSyncEnabled()
        for record in records {
            let id = record.sourceID
            guard enabled else {
                outcomes[id] = .syncOff
                continue
            }
            let current = kvs[id]
            if let current { binding.setConfig(ConfigStamps(current).revision, for: id) }
            switch SecretApplier.decide(record: record, kvs: current, applied: applied[id]) {
            case .ignore:
                outcomes[id] = .ignored
            case .hold(let reason):
                outcomes[id] = .held(reason)
            case .remove:
                do {
                    try await local.setSourceSecrets(nil, for: id)
                    binding.setCredential(nil, for: id)
                    applied[id] = record.stamp
                    outcomes[id] = .removed
                } catch {
                    outcomes[id] = .failed
                }
            case .apply:
                guard let payload = record.payload, let stamps = record.configStamps else {
                    outcomes[id] = .failed
                    continue
                }
                do {
                    try await local.setSourceSecrets(payload.secrets, for: id)
                    binding.setCredential(stamps.revision, for: id)
                    applied[id] = record.stamp
                    outcomes[id] = .applied(supplements: payload)
                } catch {
                    outcomes[id] = .failed
                }
            }
        }
        return outcomes
    }
}
