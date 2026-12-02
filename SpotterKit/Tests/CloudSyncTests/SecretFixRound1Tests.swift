import Foundation
import SpotterModels
import Storage
import Testing

@testable import CloudSync

/// Fix round 1: serialized binding (C1), atomic apply (C2), bound tombstones (C3), commit-after-success (I1),
/// fail-closed writes (I2), conflict reporting (I3), supplement scope (M).
@Suite struct SecretFixRound1Tests {
    typealias F = SecretFixtures
    typealias Service = SecretSyncService

    /// Suspends `isSyncEnabled` until opened, so a test can interleave work with a suspended `receive`.
    actor Gate {
        private var continuation: CheckedContinuation<Void, Never>?
        private(set) var entered = 0
        private var isOpen = false
        func pass() async -> Bool {
            entered += 1
            if !isOpen { await withCheckedContinuation { continuation = $0 } }
            return true
        }
        func open() { isOpen = true; continuation?.resume(); continuation = nil }
    }

    final class Box<T: Sendable>: @unchecked Sendable {
        private let lock = NSLock()
        private var value: T
        init(_ value: T) { self.value = value }
        func get() -> T { lock.withLock { value } }
        func set(_ v: T) { lock.withLock { value = v } }
    }

    private func service(
        local: any SecretStore, transport: any SecretsTransport,
        enabled: @escaping @Sendable () async -> Bool = { true }
    ) -> Service {
        let clock = Box<Int64>(5_000)
        return Service(
            local: local, transport: transport, isSyncEnabled: enabled,
            nextStamp: { let next = clock.get() + 1; clock.set(next); return F.st(next) })
    }

    private func kvs(_ source: Source, at millis: Int64 = 10) -> SourceSyncRecord {
        SourceSyncProjection.record(from: source, stamp: F.st(millis))
    }

    private func record(_ source: Source, _ kvs: SourceSyncRecord, password: String, stamp: Int64) -> SecretRecord {
        F.live(source, secrets: SourceSecrets(xtreamPassword: password), config: ConfigStamps(kvs), stamp: F.st(stamp))
    }

    // MARK: C1

    @Test func aSetConfigThatLandsMidAwaitDropsTheOldRecordAndLeavesTheBindingUntouched() async throws {
        let local = InMemorySecretStore()
        let gate = Gate()
        let svc = service(local: local, transport: InMemorySecretsTransport(cloud: InMemorySecretsCloud()), enabled: { await gate.pass() })
        let source = F.xtream()
        let r1 = kvs(source, at: 10)
        let r2 = r1.adopting(kvs(source, at: 50), server: true)
        await svc.setConfig(ConfigStamps(r1), for: source.id)
        let rec = record(source, r1, password: "old-connection", stamp: 100)

        let task = Task { try await svc.receive([rec], kvs: [source.id: r1], applyConnection: SecretFixtures.accept) }
        while await gate.entered == 0 { await Task.yield() }
        await svc.setConfig(ConfigStamps(r2), for: source.id)  // a local connection edit, mid-suspension
        await gate.open()
        let outcomes = try await task.value

        #expect(outcomes[source.id] == .ignored)
        #expect(try await local.sourceSecrets(source.id) == nil)
        let state = await svc.state
        #expect(state.binding.config[source.id] == ConfigStamps(r2).revision)
        #expect(state.binding.credential[source.id] == nil)
        #expect(state.appliedStamps[source.id] == nil)
        #expect(await !svc.mayRequest(sourceID: source.id))
    }

    @Test func receiveNeverTakesTheCallersSnapshotAsTheCurrentPair() async throws {
        let svc = service(local: InMemorySecretStore(), transport: InMemorySecretsTransport(cloud: InMemorySecretsCloud()))
        let source = F.xtream()
        let r1 = kvs(source)
        // The service was never told this pair: a caller snapshot alone must not open the gate.
        let outcomes = try await svc.receive([record(source, r1, password: "pw", stamp: 100)], kvs: [source.id: r1], applyConnection: SecretFixtures.accept)
        #expect(outcomes[source.id] == .ignored)
        #expect(await svc.state.binding.config.isEmpty)
    }

    @Test func publishAndHeldRecordsNeverSatisfyTheBinding() async throws {
        let svc = service(local: InMemorySecretStore(), transport: InMemorySecretsTransport(cloud: InMemorySecretsCloud()))
        let source = F.xtream()
        let r1 = kvs(source)
        await svc.setConfig(ConfigStamps(r1), for: source.id)
        #expect(await svc.publish(secrets: SourceSecrets(xtreamPassword: "pw"), source: source, configStamps: ConfigStamps(r1)) == .uploaded)
        #expect(await !svc.mayRequest(sourceID: source.id))  // upload is not validation
        // Only explicit local validation against the CURRENT pair satisfies it.
        #expect(await !svc.markValidated(ConfigStamps(kvs(source, at: 99)), for: source.id))
        #expect(await !svc.mayRequest(sourceID: source.id))
        #expect(await svc.markValidated(ConfigStamps(r1), for: source.id))
        #expect(await svc.mayRequest(sourceID: source.id))
    }

    // MARK: C2 + I1

    private final class SourceBox: @unchecked Sendable {
        let lock = NSLock()
        var source: Source
        var failNext = false
        var calls: [Service.ConnectionApplyMode] = []
        init(_ source: Source) { self.source = source }
    }

    private func applier(_ box: SourceBox, kvs: SourceSyncRecord) -> Service.ConnectionApplier {
        { _, payload, mode in
            try box.lock.withLock {
                box.calls.append(mode)
                if box.failNext { box.failNext = false; throw SecretRecord.DecodingFailure.corrupt }
                box.source = mode == .adopt ? payload.adopting(box.source, kvs: kvs) : payload.filling(box.source)
            }
            return true
        }
    }

    @Test func aNewerRecordAdoptsTheWholeConnectionAtomicallyEvenWhenTheKVSPairIsUnchanged() async throws {
        let local = InMemorySecretStore()
        let svc = service(local: local, transport: InMemorySecretsTransport(cloud: InMemorySecretsCloud()))
        let id = SourceID.new()
        let oldHolder = F.xtream(id: id, server: "https://example.com:8080")  // KVS origin; local /old below
        let withOld = F.xtream(id: id, server: "https://example.com:8080/old")
        let withNew = F.xtream(id: id, server: "https://example.com:8080/new")
        let pair = kvs(oldHolder)
        try await local.setSourceSecrets(SourceSecrets(xtreamPassword: "pw-old"), for: id)
        await svc.setConfig(ConfigStamps(pair), for: id)
        let rec = F.live(withNew, secrets: SourceSecrets(xtreamPassword: "pw-new"), config: ConfigStamps(pair), stamp: F.st(100))
        let box = SourceBox(withOld)

        let outcomes = try await svc.receive([rec], kvs: [id: pair], applyConnection: applier(box, kvs: pair))
        guard case .applied = outcomes[id] else { Issue.record("not applied: \(String(describing: outcomes[id]))"); return }
        #expect(box.source.xtreamServer == withNew.xtreamServer)  // /new, not /old
        #expect(try await local.sourceSecrets(id)?.xtreamPassword == "pw-new")
        #expect(box.calls == [.adopt])
    }

    @Test func aFailedConnectionApplyRollsTheSecretsBackAndTheSameRecordIsReevaluatedOnRetry() async throws {
        let local = InMemorySecretStore()
        let svc = service(local: local, transport: InMemorySecretsTransport(cloud: InMemorySecretsCloud()))
        let source = F.xtream(server: "https://example.com:8080/new")
        let pair = kvs(F.xtream(id: source.id, server: "https://example.com:8080"))
        try await local.setSourceSecrets(SourceSecrets(xtreamPassword: "pw-old"), for: source.id)
        await svc.setConfig(ConfigStamps(pair), for: source.id)
        let rec = F.live(source, secrets: SourceSecrets(xtreamPassword: "pw-new"), config: ConfigStamps(pair), stamp: F.st(100))
        let box = SourceBox(F.xtream(id: source.id, server: "https://example.com:8080"))
        box.failNext = true
        let before = await svc.state

        let failed = try await svc.receive([rec], kvs: [source.id: pair], applyConnection: applier(box, kvs: pair))
        #expect(failed[source.id] == .failed)
        #expect(try await local.sourceSecrets(source.id)?.xtreamPassword == "pw-old")  // rolled back
        #expect(await svc.state == before)  // binding and watermark untouched

        let retry = try await svc.receive([rec], kvs: [source.id: pair], applyConnection: applier(box, kvs: pair))
        guard case .applied = retry[source.id] else { Issue.record("retry skipped: \(String(describing: retry[source.id]))"); return }
        #expect(try await local.sourceSecrets(source.id)?.xtreamPassword == "pw-new")
        #expect(await svc.state.appliedStamps[source.id] == F.st(100))
    }

    @Test func aFailedSecretsWriteLeavesBindingAndWatermarkUntouched() async throws {
        let svc = service(local: FailingWriteStore(), transport: InMemorySecretsTransport(cloud: InMemorySecretsCloud()))
        let source = F.xtream()
        let pair = kvs(source)
        await svc.setConfig(ConfigStamps(pair), for: source.id)
        let before = await svc.state
        let out = try await svc.receive([record(source, pair, password: "pw", stamp: 100)], kvs: [source.id: pair], applyConnection: SecretFixtures.accept)
        #expect(out[source.id] == .failed)
        #expect(await svc.state == before)
    }

    @Test func duplicateAndOlderDeliveriesFillNothingAndChangeNothing() async throws {
        let local = InMemorySecretStore()
        let svc = service(local: local, transport: InMemorySecretsTransport(cloud: InMemorySecretsCloud()))
        let id = SourceID.new()
        let full = F.xtream(id: id, server: "https://example.com:8080/new", username: "a@example.com")
        let pair = kvs(F.xtream(id: id, server: "https://example.com:8080", username: nil))
        await svc.setConfig(ConfigStamps(pair), for: id)
        let rec = F.live(full, secrets: SourceSecrets(xtreamPassword: "pw-new"), config: ConfigStamps(pair), stamp: F.st(100))
        let box = SourceBox(F.xtream(id: id, server: "https://example.com:8080", username: nil))
        _ = try await svc.receive([rec], kvs: [id: pair], applyConnection: applier(box, kvs: pair))
        let adopted = box.source
        let stateAfter = await svc.state
        try await local.setSourceSecrets(SourceSecrets(xtreamPassword: "newer-local"), for: id)

        // The same record again, and an older one with a different password.
        let older = F.live(full, secrets: SourceSecrets(xtreamPassword: "ancient"), config: ConfigStamps(pair), stamp: F.st(50))
        let out = try await svc.receive([rec], kvs: [id: pair], applyConnection: applier(box, kvs: pair))
        let outOld = try await svc.receive([older], kvs: [id: pair], applyConnection: applier(box, kvs: pair))
        #expect(out[id] == .filled(supplements: rec.payload!))
        #expect(outOld[id] == .filled(supplements: older.payload!))
        #expect(box.source == adopted)  // filling a complete source changes nothing
        #expect(try await local.sourceSecrets(id)?.xtreamPassword == "newer-local")  // no secrets write
        #expect(await svc.state == stateAfter)
        #expect(box.calls == [.adopt, .fillMissing, .fillMissing])
    }

    @Test func fillingNeverOverwritesARicherLocalServerOrUsername() {
        let id = SourceID.new()
        let payload = SecretPayload(
            secrets: SourceSecrets(), serverURL: URL(string: "https://example.com:8080/new"), username: "a@example.com")
        let richer = F.xtream(id: id, server: "https://example.com:8080/old", username: "bob")
        #expect(payload.filling(richer) == richer)
    }

    // MARK: C3

    @Test func aNewerTombstoneForADifferentValidatedConnectionRemovesNothing() async throws {
        let local = InMemorySecretStore()
        let svc = service(local: local, transport: InMemorySecretsTransport(cloud: InMemorySecretsCloud()))
        let source = F.xtream()
        let old = kvs(source, at: 10)
        let current = old.adopting(kvs(source, at: 60), server: true)  // user validated a new connection here
        try await local.setSourceSecrets(SourceSecrets(xtreamPassword: "new-conn-pw"), for: source.id)
        await svc.setConfig(ConfigStamps(current), for: source.id)
        await svc.markValidated(ConfigStamps(current), for: source.id)
        let tomb = SecretRecord.tombstone(sourceID: source.id, configStamps: ConfigStamps(old), stamp: F.st(900))
        let unpaired = SecretRecord.tombstone(sourceID: source.id, stamp: F.st(901))

        let out = try await svc.receive([tomb], kvs: [source.id: current], applyConnection: SecretFixtures.accept)
        let outUnpaired = try await svc.receive([unpaired], kvs: [source.id: current], applyConnection: SecretFixtures.accept)
        #expect(out[source.id] == .held(.bindingMismatch))
        #expect(outUnpaired[source.id] == .held(.bindingMismatch))
        #expect(try await local.sourceSecrets(source.id)?.xtreamPassword == "new-conn-pw")
        #expect(await svc.mayRequest(sourceID: source.id))
    }

    @Test func aTombstoneForTheLiveConnectionOrForNoSourceRemovesBothVariants() async throws {
        let backend = InMemoryKeychainBackend()
        let local = KeychainSecretStore(policy: .sourcesOnly, backend: backend)
        let svc = service(local: local, transport: InMemorySecretsTransport(cloud: InMemorySecretsCloud()))
        let source = F.xtream()
        let account = "source.\(source.id.rawValue.uuidString)"
        let pair = kvs(source)
        backend.seed(account: account, data: Data("{}".utf8), synchronizable: false)
        backend.seed(account: account, data: Data("{}".utf8), synchronizable: true)
        await svc.setConfig(ConfigStamps(pair), for: source.id)
        let match = SecretRecord.tombstone(sourceID: source.id, configStamps: ConfigStamps(pair), stamp: F.st(900))
        #expect(try await svc.receive([match], kvs: [source.id: pair], applyConnection: SecretFixtures.accept)[source.id] == .removed)
        #expect(backend.items.filter { $0.account == account }.isEmpty)

        let gone = F.xtream()
        try await local.setSourceSecrets(SourceSecrets(xtreamPassword: "x"), for: gone.id)
        await svc.setConfig(nil, for: gone.id)
        let tomb = SecretRecord.tombstone(sourceID: gone.id, configStamps: ConfigStamps(pair), stamp: F.st(901))
        #expect(try await svc.receive([tomb], kvs: [:], kvsTombstones: [gone.id], applyConnection: SecretFixtures.accept)[gone.id] == .removed)
        #expect(try await local.sourceSecrets(gone.id) == nil)
    }

    @Test func removeCarriesTheSourcesCurrentPairOnTheTombstone() async throws {
        let cloud = InMemorySecretsCloud()
        let transport = InMemorySecretsTransport(cloud: cloud)
        let svc = service(local: InMemorySecretStore(), transport: transport)
        let source = F.xtream()
        let pair = ConfigStamps(kvs(source))
        await svc.setConfig(pair, for: source.id)
        #expect(await svc.publish(secrets: SourceSecrets(xtreamPassword: "pw"), source: source, configStamps: pair) == .uploaded)
        _ = try await svc.remove(sourceID: source.id)
        let stored = try await transport.fetch(source.id)
        #expect(stored?.isDeleted == true)
        #expect(stored?.configStamps == pair)
    }

    // MARK: I2

    private func damaged(_ source: Source, stamp: Data, payload: Data = Data("garbage".utf8)) -> SecretRecordFields {
        SecretRecordFields(
            sourceID: source.id.rawValue.uuidString, configStamp: Data("{}".utf8), stamp: stamp, deleted: 0,
            encryptedPayload: payload)
    }

    @Test func anOlderWriteNeverOverwritesANewerUndecodableRecord() async throws {
        let cloud = InMemorySecretsCloud()
        let transport = InMemorySecretsTransport(cloud: cloud)
        let source = F.xtream()
        let newer = damaged(source, stamp: try SyncCoding.encode(F.st(500)))
        cloud.seedWire(newer)
        await #expect(throws: SecretsTransportError.unreadableExisting) {
            _ = try await transport.save(F.live(source, secrets: SourceSecrets(xtreamPassword: "pw"), config: F.stamps(source, at: F.st(1)), stamp: F.st(10)))
        }
        #expect(cloud.wireRecords() == [newer])
    }

    @Test func anUnreadableExistingStampFailsClosed() async throws {
        let cloud = InMemorySecretsCloud()
        let transport = InMemorySecretsTransport(cloud: cloud)
        let source = F.xtream()
        let weird = damaged(source, stamp: Data("???".utf8))
        cloud.seedWire(weird)
        await #expect(throws: SecretsTransportError.unreadableExisting) {
            _ = try await transport.save(F.live(source, secrets: SourceSecrets(), config: F.stamps(source, at: F.st(1)), stamp: F.st(10)))
        }
        #expect(cloud.wireRecords() == [weird])
    }

    @Test func aNewerWriteStillReplacesAnOlderUndecodablePayload() async throws {
        let cloud = InMemorySecretsCloud()
        let transport = InMemorySecretsTransport(cloud: cloud)
        let source = F.xtream()
        cloud.seedWire(damaged(source, stamp: try SyncCoding.encode(F.st(5))))
        let fresh = F.live(source, secrets: SourceSecrets(xtreamPassword: "pw"), config: F.stamps(source, at: F.st(1)), stamp: F.st(10))
        #expect(try await transport.save(fresh) == .saved)
        #expect(try await transport.fetch(source.id) == fresh)
    }

    @Test func theOutboxReportsABlockedSourceAndKeepsItsRecordQueued() async throws {
        let cloud = InMemorySecretsCloud()
        let transport = InMemorySecretsTransport(cloud: cloud)
        let outbox = SecretsOutbox(transport: transport)
        let blocked = F.xtream(), fine = F.xtream()
        cloud.seedWire(damaged(blocked, stamp: try SyncCoding.encode(F.st(500))))
        await outbox.enqueue(F.live(blocked, secrets: SourceSecrets(), config: F.stamps(blocked, at: F.st(1)), stamp: F.st(10)))
        await outbox.enqueue(F.live(fine, secrets: SourceSecrets(), config: F.stamps(fine, at: F.st(1)), stamp: F.st(11)))
        let result = await outbox.flush()
        #expect(result.blocked == [blocked.id] && result.flushed == 1 && !result.unavailable)
        #expect(await outbox.pendingCount == 1)
    }

    // MARK: I3

    @Test func aStalePublishReturnsTheConflictAndTheWinnerAndDoesNotAdvanceTheWatermark() async throws {
        let cloud = InMemorySecretsCloud()
        let phone = InMemorySecretsTransport(cloud: cloud), tv = InMemorySecretsTransport(cloud: cloud)
        let svc = service(local: InMemorySecretStore(), transport: phone)
        let source = F.xtream()
        let pair = kvs(source)
        let winner = F.live(source, secrets: SourceSecrets(xtreamPassword: "tv"), config: ConfigStamps(pair), stamp: F.st(900_000, 0, F.tv))
        _ = try await tv.save(winner)

        let outcome = await svc.publish(secrets: SourceSecrets(xtreamPassword: "phone"), source: source, configStamps: ConfigStamps(pair))
        #expect(outcome == .superseded(winner: winner))
        #expect(await svc.state.appliedStamps[source.id] == nil)
        #expect(try await phone.fetch(source.id) == winner)
        #expect(await svc.pendingUploads == 1)  // the loser stays queued until the winner is applied
    }

    // MARK: M

    @Test func serverSupplementOnlyWhenKVSHoldsAnOriginOnly() {
        let s = SourceSecrets(xtreamPassword: "pw")
        #expect(SecretPayload.make(secrets: s, source: F.xtream(server: "https://example.com:8080"))?.serverURL == nil)
        for server in ["https://example.com/p", "https://example.com/?q=1", "https://example.com/#f"] {
            #expect(SecretPayload.make(secrets: s, source: F.xtream(server: server))?.serverURL == URL(string: server))
        }
        #expect(SecretPayload.make(secrets: s, source: F.m3u()) != nil)  // M3U has no server and still projects
        #expect(SecretPayload.make(secrets: s, source: F.m3u())?.serverURL == nil)
    }

    @Test func usernameSupplementWhenKVSLacksAnEmail() {
        let s = SourceSecrets()
        #expect(SecretPayload.make(secrets: s, source: F.xtream(username: "alice"))?.username == nil)
        #expect(SecretPayload.make(secrets: s, source: F.xtream(username: "a@example.com"))?.username == "a@example.com")
        #expect(SecretPayload.make(secrets: s, source: F.xtream(username: "user.name"))?.username == nil)
    }

    @Test func anUnprojectableXtreamSourceStaysFullyLocal() async throws {
        let s = SourceSecrets(xtreamPassword: "pw")
        let noServer = Source(id: .new(), name: "X", kind: .xtream, xtreamServer: nil, xtreamUsername: "u", addedAt: Date())
        let ftp = F.xtream(server: "ftp://example.com/x")
        for source in [noServer, ftp] {
            #expect(SecretPayload.staysLocal(source))
            #expect(SecretPayload.make(secrets: s, source: source) == nil)
        }
        #expect(!SecretPayload.staysLocal(F.m3u()) && !SecretPayload.staysLocal(F.xtream()))

        let transport = InMemorySecretsTransport(cloud: InMemorySecretsCloud())
        let svc = service(local: InMemorySecretStore(), transport: transport)
        #expect(await svc.publish(secrets: s, source: noServer, configStamps: F.stamps(noServer, at: F.st(1))) == .skippedLocalOnly)
        #expect(transport.totalCalls == 0)
        #expect(await svc.pendingUploads == 0)
        #expect(await svc.state.appliedStamps.isEmpty)
    }
}

private struct FailingWriteStore: SecretStore {
    func data(for account: String) async throws -> Data? { nil }
    func setData(_ data: Data?, for account: String) async throws { throw KeychainError(status: -25308) }
    func storeIfAbsent(_ data: Data, for account: String) async throws -> Data { data }
}
