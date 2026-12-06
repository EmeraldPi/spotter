import CloudSync
import Foundation
import SpotterModels
import Storage

/// The secrets side of the coordinator: the binding pairs, the CloudKit transport cycle and the credential retry.
///
/// A connection pair (`ConfigStamps`) normally comes from the source's record in the synced Sources document.
/// A source that has no record yet (the first join has not happened: sync is still waiting for its initial
/// sync, or consent is held) gets a LOCAL PLACEHOLDER pair (millis 0, never produced by a real stamp). Its
/// credentials are validated and stored under it; when the real record appears the pair is re-bound ONLY if the
/// source was bound under a placeholder, and only then are its credentials uploaded.
extension SyncCoordinator {
    // MARK: Documents and pairs

    func currentDocument() async -> SourcesSyncDocument? {
        let state = await stateStore.load().state
        guard let data = state.documents[SyncKeys.sources] else { return nil }
        return try? SyncCoding.decode(SourcesSyncDocument.self, from: data)
    }

    static func isLive(_ record: SourceSyncRecord, in document: SourcesSyncDocument) -> Bool {
        guard let tombstone = document.tombstones[record.id] else { return true }
        return !(tombstone > record.latestStamp)
    }

    func placeholderPair() -> ConfigStamps {
        repeat { placeholderCounter &+= 1 } while placeholderCounter == 0  // zero is the reserved seed counter
        let stamp = SyncStamp(millis: 0, counter: placeholderCounter, device: deviceID ?? .new())
        return ConfigStamps(server: stamp, username: stamp)
    }

    /// Tells the secrets service every live source's current connection pair, BEFORE the sources are applied
    /// (a source with no known pair would otherwise read as "nothing to wait for"). A changed pair blocks
    /// requests until matching credentials are applied. `rebind` re-satisfies a source whose credentials this device
    /// already holds and that has no pair they were bound to: one bound under a local placeholder (its real record
    /// just appeared) and one whose stored credentials PREDATE sync (its FIRST pair arrives with the FIRST join of
    /// this install, `firstJoinOpen`; after that a missing pair is never taken as "predates sync").
    ///
    /// Holding a Keychain item is NOT evidence that it belongs to the connection being bound. The rebind therefore
    /// requires `credentialsBelong(to:id:)`: the local source (whose stored credentials were validated against ITS
    /// connection) must carry exactly the connection the record names, and the Keychain must hold the secret that kind
    /// needs. A first pair that names a DIFFERENT connection (a peer changed it before this device ever bound) stays
    /// gated: no provider request, no upload, until a matching synced record arrives or the user validates the
    /// credentials. A source that is already stuck without that history is not healed either, for the same reason.
    /// A pair that CHANGED after binding never rebinds here: it blocks until matching credentials are applied.
    /// Returns whether a readable sources document was reconciled (the only thing that can establish the gate's verdict while
    /// sync is on: an absent or unreadable document supplies no evidence about which connection the stored passwords belong to).
    @discardableResult
    func reconcilePairs(rebind: Bool) async -> Bool {
        guard let document = await currentDocument() else { return false }
        let state = await service.state
        let firstJoin = firstJoinOpen
        for (id, record) in document.records where Self.isLive(record, in: document) {
            let pair = ConfigStamps(record)
            let current = state.configPairs[id]
            if current == pair { continue }
            let wasSatisfied = await service.mayRequest(sourceID: id)
            await service.setConfig(pair, for: id)
            guard rebind, wasSatisfied else { continue }
            let eligible = current == nil ? firstJoin : current?.isLocalPlaceholder == true
            if eligible, await credentialsBelong(to: record, id: id) { _ = await service.markValidated(pair, for: id) }
        }
        if rebind { firstJoinOpen = false }  // the first join has been reconciled
        return true
    }

    /// Evidence that the credentials stored for `id` belong to the connection `record` names: the local source
    /// projects to the same kind, server and username, and the Keychain holds the secret that kind needs (an Xtream
    /// password, an M3U address). Read errors count as no evidence.
    func credentialsBelong(to record: SourceSyncRecord, id: SourceID) async -> Bool {
        guard let local = sources.sources.first(where: { $0.id == id }) else { return false }
        let projected = SourceSyncProjection.record(from: local, stamp: SyncStamp(millis: 0, counter: 0, device: .new()))
        guard projected.kind.value == record.kind.value,
              projected.xtreamServer.value == record.xtreamServer.value,
              projected.xtreamUsername.value == record.xtreamUsername.value,
              let secrets = (try? await loadSecrets(id)) ?? nil else { return false }
        switch local.kind {
        case .xtream: return !(secrets.xtreamPassword ?? "").isEmpty
        case .m3u: return secrets.m3uURL != nil
        }
    }

    // MARK: Cycle

    /// Pull records, flush the queue, upload what this device never uploaded, retry sources waiting for
    /// credentials. Coalesced: a trigger that arrives while a cycle runs makes it run once more.
    func secretsCycle() async {
        guard !isInert, started, consent.isEnabled else {
            await refreshAwaiting()
            return
        }
        if secretsCycleRunning {
            secretsCycleRerun = true
            return
        }
        secretsCycleRunning = true
        repeat {
            secretsCycleRerun = false
            await pullSecrets()
            await flushSecrets()
            await ensureUploaded()
            await refreshAwaiting()
        } while secretsCycleRerun
        secretsCycleRunning = false
    }

    func pullSecrets() async {
        guard consent.isEnabled else { return }
        // An unavailable transport is not an error: the sources keep reading "needs login" and the next
        // trigger (`.active`, a remote change, a push) tries again. The redacted outcome feeds diagnostics only.
        do {
            let records = try await transport.fetchAll()
            noteFetch(.fetched(count: records.count, at: now()))
            await receiveSecrets(records)
        } catch let error as SecretsTransportError {
            noteFetch(.failed(reason: Self.transportReason(of: error), code: failureCode(for: error), at: now()))
        } catch {
            noteFetch(.failed(reason: .other, code: failureCode(for: error), at: now()))
        }
    }

    func receiveSecrets(_ records: [SecretRecord]) async {
        guard !records.isEmpty else { return }
        let document = await currentDocument()
        var live: [SourceID: SourceSyncRecord] = [:]
        var tombstoned: Set<SourceID> = []
        if let document {
            for (id, record) in document.records where Self.isLive(record, in: document) { live[id] = record }
            tombstoned = Set(document.tombstones.keys).subtracting(live.keys)
        }
        let applier: SecretSyncService.ConnectionApplier = { [weak self] id, payload, mode in
            guard let self else { return false }
            return await self.applyConnection(id, payload: payload, mode: mode)
        }
        guard let outcomes = try? await service.receive(
            records, kvs: live, kvsTombstones: tombstoned, applyConnection: applier) else { return }
        await persistSecretState()
        var arrived: Set<SourceID> = []
        for (id, outcome) in outcomes {
            switch outcome {
            case .applied, .filled: arrived.insert(id)
            default: break
            }
        }
        scheduleCredentialRefresh(arrived)
    }

    /// The connection part of a record: the full server and username of a NEWER record (`adopt`), or only what an
    /// older one fills in (`fillMissing`). Declines when the source is not in the store yet (retried later) or when
    /// the record's pair (`expecting`, default: the pair the record carried when it was decided) no longer equals
    /// the CURRENT KVS projection pair of the source: the store re-checks that inside its own edit.
    func applyConnection(
        _ id: SourceID, payload: SecretPayload, mode: SecretSyncService.ConnectionApplyMode, expecting pair: ConfigStamps? = nil
    ) async -> Bool {
        guard let local = sources.sources.first(where: { $0.id == id }),
              let record = await currentDocument()?.records[id] else { return false }
        let expected = pair ?? ConfigStamps(record)
        let updated = mode == .adopt ? payload.adopting(local, kvs: record) : payload.filling(local)
        return await sources.applyConnection(of: updated, verifying: { [self] in
            guard let document = await currentDocument(), let current = document.records[id],
                  Self.isLive(current, in: document) else { return false }
            return ConfigStamps(current) == expected
        })
    }

    func flushSecrets() async {
        // Queued uploads leave only while pushes are not held: after an account switch the queue waits for the
        // user's next explicit edit, so nothing written for the old account reaches the new one.
        guard consent.isEnabled else { return }
        let result = await service.flush()  // each queued record is fenced at send time (`mayUpload`)
        if !result.superseded.isEmpty { await receiveSecrets(result.superseded) }
        await persistSecretState()
    }

    /// Uploads the credentials of every local source this device owes CloudKit: one it has no evidence for (a relaunch
    /// lost the in-memory queue, or sync was off when they were saved), or one whose newest LOCAL intent (a validated
    /// commit or a queued upload, persisted in `localIntentStamps`) is newer than the last confirmed or applied
    /// record (a validated edit that never confirmed, e.g. blocked by quota across a relaunch). A source whose record
    /// this device applied or confirmed, with no newer local intent, is skipped, so a receiving device never writes
    /// the record back.
    private func ensureUploaded() async {
        guard consent.isEnabled else { return }
        let state = await service.state
        for source in sources.sources {
            let id = source.id
            let owed = state.localIntentStamps[id].map { intent in state.appliedStamps[id].map { intent > $0 } ?? true } ?? false
            guard (state.appliedStamps[id] == nil && !state.uploadedSources.contains(id)) || owed,
                  let pair = state.configPairs[id], mayUploadSecrets(id, pair: pair),
                  !SecretPayload.staysLocal(source), await service.mayRequest(sourceID: id),
                  let secrets = try? await loadSecrets(id) else { continue }
            if owed {
                // The persisted ORIGINAL intent: confirm it if it already landed, or retry it with the SAME stamp;
                // never mint a newer stamp over a credential CloudKit may already hold (or a peer's later edit).
                let outcome = await service.replay(
                    secrets: secrets, source: source, configStamps: pair,
                    persistIntent: { [weak self] stamp in await self?.persistIntentDurably(id: id, stamp: stamp) ?? false })
                if case .superseded(let winner) = outcome { await receiveSecrets([winner]) }
                await persistSecretState()
            } else {
                await publish(secrets, source: source, pair: pair)
            }
        }
    }

    func publish(_ secrets: SourceSecrets, source: Source, pair: ConfigStamps) async {
        // A validated edit is queued even while its binding is unpublished (quota, a closed gate, a held switch): the
        // send-time fence (`mayUpload`) keeps it queued untouched and the next flush sends it once the metadata is out.
        guard consent.isEnabled, !pair.isLocalPlaceholder else { return }
        let outcome = await service.publish(
            secrets: secrets, source: source, configStamps: pair,
            persistIntent: { [weak self] stamp in await self?.persistIntentDurably(id: source.id, stamp: stamp) ?? false })
        if case .superseded(let winner) = outcome { await receiveSecrets([winner]) }
        await persistSecretState()
    }

    // MARK: Outbound fence

    /// True when the CURRENT account's key-value cache holds the source's live record with exactly this pair: the
    /// binding has been published, so credentials uploaded for it can be matched by other devices. A seed stamp
    /// identifies a binding, it does not prove one was published (a held switch adopts seeds locally).
    func bindingPublished(_ id: SourceID, pair: ConfigStamps) -> Bool {
        guard let data = store.data(forKey: SyncKeys.sources),
              case .readable(let envelope) = SyncEnvelope<SourcesSyncDocument>.read(data),
              let record = envelope.body.records[id], Self.isLive(record, in: envelope.body) else { return false }
        return ConfigStamps(record) == pair
    }

    /// The send-time fence for ONE queued record (live or tombstone): sync on, no parked or installed switch, and
    /// for a live record the published binding with exactly its pair. Evaluated by the outbox right before each
    /// save, so no flush path (publish, remove, the periodic flush) can bypass it.
    func mayUpload(_ record: SecretRecord) -> Bool {
        guard consent.isEnabled, !engine.isPushHeld, pendingSwitch == nil else { return false }
        if record.isDeleted { return true }
        guard let pair = record.configStamps else { return false }
        return bindingPublished(record.sourceID, pair: pair)
    }

    /// Outbound secrets sweeps (the upload sweep) need sync on, no held push (the account was not
    /// switched under us), a real pair, and a published binding. Local validation stays available without it.
    func mayUploadSecrets(_ id: SourceID, pair: ConfigStamps) -> Bool {
        consent.isEnabled && !engine.isPushHeld && !pair.isLocalPlaceholder && bindingPublished(id, pair: pair)
    }

    // MARK: Credential retry

    /// Recomputes which local sources wait for credentials (never an error state) and force-refreshes the ones
    /// that stopped waiting.
    func refreshAwaiting() async {
        var waiting: Set<SourceID> = []
        var released: Set<SourceID> = []
        for source in sources.sources {
            if await service.mayRequest(sourceID: source.id) {
                if awaitingCredentials.contains(source.id) { released.insert(source.id) }
            } else {
                waiting.insert(source.id)
            }
        }
        setAwaiting(waiting)
        scheduleCredentialRefresh(released)
    }

    /// A forced load once credentials that belong to the source's connection are in place: the first load of a
    /// source added by sync, or one whose connection supplements just arrived. The store's own gate still decides.
    func scheduleCredentialRefresh(_ ids: Set<SourceID>) {
        guard !ids.isEmpty else { return }
        let sources = sources
        let task = Task { @MainActor in
            for id in ids.sorted(by: { $0.rawValue.uuidString < $1.rawValue.uuidString }) {
                await sources.refresh(id, force: true)
            }
        }
        refreshTasks.append(task)
    }

    // MARK: Persistence

    @discardableResult
    func persistSecretState() async -> Bool {
        persistSequence += 1
        let sequence = persistSequence
        let state = await service.state
        return await secretFile.save(state, sequence: sequence)
    }

    /// The write-ahead save of an upload intent for EXACTLY `stamp`: the service queues and sends the record only if
    /// this reports success. The state is read after the gate, and it must hold that very stamp as the source's
    /// intent; if the intent moved on (a newer publisher) the acknowledgement is refused, never given for another stamp.
    func persistIntentDurably(id: SourceID, stamp: SyncStamp) async -> Bool {
        await stageIntentGateForTesting?()
        persistSequence += 1
        let sequence = persistSequence
        let state = await service.state
        guard state.localIntentStamps[id] == stamp else { return false }
        return await secretFile.save(state, sequence: sequence)
    }

    // MARK: Listening

    func startListening() {
        let changes = store.changes
        let pushes = transport.remoteChanges
        listenTasks.append(Task { [weak self] in
            for await change in changes {
                guard let self else { return }
                await self.handleRemote(change)
            }
        })
        listenTasks.append(Task { [weak self] in
            for await _ in pushes {
                guard let self else { return }
                await self.secretsCycle()
            }
        })
    }

    /// The synchronous half of an account-change announcement: the coordinator entry (`pendingSwitch`) and the engine's
    /// write fence, both with the announcement's identity. Returns the id.
    @discardableResult
    func announceSwitch(_ change: KeyValueSyncChange) -> Int {
        switchSequence += 1
        pendingSwitch = PendingSwitch(change: change, id: switchSequence)
        engine.accountChangeAnnounced(id: switchSequence)
        return switchSequence
    }

    func handleRemote(_ change: KeyValueSyncChange) async {
        guard !isInert, started else { return }
        if change.reason == .accountChange {
            // Known BEFORE the serial gate: an already-queued write-capable pass finds the switch first, and the
            // engine's write fence refuses any push already in flight (same-fingerprint replacements included).
            let id = announceSwitch(change)
            // Durable BEFORE anything can park or end: a process that dies with the delivery still blocked restarts
            // pull-only against the replaced account (the engine applies the marked switch at `start`).
            await engine.persistAnnouncedSwitch(id: id)
        }
        await gate.run { await self.remoteLocked(change) }
        // Credentials-missing sources are retried on every remote change.
        await secretsCycle()
    }
}

extension ConfigStamps {
    /// A pair made on this device for a source that has no synced record yet (millis 0 never occurs in a real
    /// stamp). The reserved SEED stamp (zero millis and counter, see `isSeed`) is deliberately excluded: a seeded
    /// KVS record is a real binding, so its pair is uploaded, published and never auto-revalidated by
    /// `reconcilePairs` on a remote change (only a placeholder rebinds).
    var isLocalPlaceholder: Bool { server.millis == 0 && username.millis == 0 && !isSeed }
}
