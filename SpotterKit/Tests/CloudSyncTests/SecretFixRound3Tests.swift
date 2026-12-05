import Foundation
import SpotterModels
import Storage
import Testing

@testable import CloudSync

/// Fix round 3: generation fence before every mutation, unknown-KVS hold, request hold mid-apply, confirmed
/// acks, losers stay queued, recording keeps the last projectable record.
@Suite struct SecretFixRound3Tests {
    typealias F = SecretFixtures
    typealias Gate = SecretFixRound1Tests.Gate
    typealias Box = SecretFixRound1Tests.Box

    /// Counts every write so a test can assert ZERO mutations, not just an unchanged final state.
    actor CountingStore: SecretStore {
        private var items: [String: Data] = [:]
        private(set) var writes = 0
        func data(for account: String) async throws -> Data? { items[account] }
        func setData(_ data: Data?, for account: String) async throws { writes += 1; items[account] = data }
        func storeIfAbsent(_ data: Data, for account: String) async throws -> Data { items[account] ?? data }
    }

    final class Counter: @unchecked Sendable {
        private let lock = NSLock()
        private var n = 0
        func bump() { lock.withLock { n += 1 } }
        var value: Int { lock.withLock { n } }
    }

    private func service(
        local: any SecretStore, transport: any SecretsTransport, enabled: @escaping @Sendable () async -> Bool = { true }
    ) -> SecretSyncService {
        let clock = Box<Int64>(5_000)
        return SecretSyncService(
            local: local, transport: transport, isSyncEnabled: enabled,
            nextStamp: { let next = clock.get() + 1; clock.set(next); return F.st(next) })
    }

    private func kvs(_ source: Source, at millis: Int64 = 10) -> SourceSyncRecord {
        SourceSyncProjection.record(from: source, stamp: F.st(millis))
    }

    private func rec(_ source: Source, _ kvs: SourceSyncRecord, _ password: String, _ stamp: Int64) -> SecretRecord {
        F.live(source, secrets: SourceSecrets(xtreamPassword: password), config: ConfigStamps(kvs), stamp: F.st(stamp))
    }

    // MARK: (a) fence

    @Test func aSetConfigDuringTheConsentAwaitCausesZeroWritesZeroAdoptsAndNoBindingTouch() async throws {
        let store = CountingStore()
        let gate = Gate()
        let svc = service(local: store, transport: InMemorySecretsTransport(cloud: InMemorySecretsCloud()), enabled: { await gate.pass() })
        let a = F.xtream(), b = F.xtream()
        let ka = kvs(a), kb = kvs(b)
        await svc.setConfig(ConfigStamps(ka), for: a.id)
        await svc.setConfig(ConfigStamps(kb), for: b.id)
        let adopts = Counter()
        let task = Task {
            try await svc.receive(
                [rec(a, ka, "pa", 100), rec(b, kb, "pb", 101)], kvs: [a.id: ka, b.id: kb],
                applyConnection: { _, _, _ in adopts.bump(); return true })
        }
        while await gate.entered == 0 { await Task.yield() }
        let moved = ka.adopting(kvs(a, at: 60), server: true)
        await svc.setConfig(ConfigStamps(moved), for: a.id)
        await gate.open()
        let outcomes = try await task.value

        // Round 5 (a): the abort is scoped to the changed source. A: zero writes, zero adopts, binding untouched.
        // B (unchanged) is applied normally.
        #expect(outcomes[a.id] == .ignored)
        guard case .applied = outcomes[b.id] else { Issue.record("B must not be aborted by A's change"); return }
        #expect(await store.writes == 1)
        #expect(adopts.value == 1)
        let state = await svc.state
        #expect(state.binding.config[a.id] == ConfigStamps(moved).revision)
        #expect(state.binding.credential[a.id] == nil)
        #expect(state.appliedStamps[a.id] == nil)
    }

    @Test func aStaleReceiveNeverOverwritesANewerValidatedWriteOrItsBinding() async throws {
        let store = CountingStore()
        let gate = Gate()
        let svc = service(local: store, transport: InMemorySecretsTransport(cloud: InMemorySecretsCloud()), enabled: { await gate.pass() })
        let source = F.xtream()
        let old = kvs(source)
        let new = old.adopting(kvs(source, at: 70), server: true)
        await svc.setConfig(ConfigStamps(old), for: source.id)
        let task = Task { try await svc.receive([rec(source, old, "stale", 100)], kvs: [source.id: old], applyConnection: SecretFixtures.accept) }
        while await gate.entered == 0 { await Task.yield() }
        await svc.setConfig(ConfigStamps(new), for: source.id)
        // The consent await is still open while the user commits newer validated credentials.
        #expect(try await svc.commitValidated(secrets: SourceSecrets(xtreamPassword: "validated"), for: source.id, stamps: ConfigStamps(new)))
        await gate.open()
        let outcomes = try await task.value

        #expect(outcomes[source.id] == .ignored)
        #expect(try await store.sourceSecrets(source.id)?.xtreamPassword == "validated")
        #expect(await store.writes == 1)  // only the validated write
        #expect(await svc.mayRequest(sourceID: source.id))
        let state = await svc.state
        #expect(state.binding.credential[source.id] == ConfigStamps(new).revision)
        // Round 4 (e): validation never moves the CloudKit watermark; the local intent floor keeps older records out.
        #expect(state.appliedStamps[source.id] == nil)
        #expect((state.localIntentStamps[source.id] ?? F.st(0)) > F.st(100))
    }

    @Test func aLocalValidatedWriteIsNotOverwrittenByALaterOlderRecordWithTheSamePair() async throws {
        let store = CountingStore()
        let svc = service(local: store, transport: InMemorySecretsTransport(cloud: InMemorySecretsCloud()))
        let source = F.xtream()
        let pair = kvs(source)
        await svc.setConfig(ConfigStamps(pair), for: source.id)
        #expect(try await svc.commitValidated(secrets: SourceSecrets(xtreamPassword: "mine"), for: source.id, stamps: ConfigStamps(pair)))
        let out = try await svc.receive([rec(source, pair, "older", 100)], kvs: [source.id: pair], applyConnection: SecretFixtures.accept)
        guard case .ignored = out[source.id] ?? .failed else {
            // fillOnly is acceptable only if it wrote no secrets
            #expect(try await store.sourceSecrets(source.id)?.xtreamPassword == "mine")
            return
        }
        #expect(try await store.sourceSecrets(source.id)?.xtreamPassword == "mine")
    }

    // MARK: (b) unknown vs deleted KVS

    @Test func aTombstoneRecordRemovesOnlyOnPairMatchOrAnExplicitKVSTombstoneAndHoldsOnUnknown() async throws {
        let store = CountingStore()
        let svc = service(local: store, transport: InMemorySecretsTransport(cloud: InMemorySecretsCloud()))
        let live = F.xtream(), explicit = F.xtream(), unknown = F.xtream()
        let kLive = kvs(live)
        for s in [live, explicit, unknown] { try await store.setSourceSecrets(SourceSecrets(xtreamPassword: "pw"), for: s.id) }
        await svc.setConfig(ConfigStamps(kLive), for: live.id)
        await svc.setConfig(nil, for: explicit.id)
        await svc.setConfig(nil, for: unknown.id)
        let tombs = [
            SecretRecord.tombstone(sourceID: live.id, configStamps: ConfigStamps(kLive), stamp: F.st(100)),
            SecretRecord.tombstone(sourceID: explicit.id, stamp: F.st(101)),
            SecretRecord.tombstone(sourceID: unknown.id, stamp: F.st(102)),
        ]
        let out = try await svc.receive(tombs, kvs: [live.id: kLive], kvsTombstones: [explicit.id], applyConnection: SecretFixtures.accept)
        #expect(out[live.id] == .removed)                              // (i) pair-match against a live record
        #expect(out[explicit.id] == .removed)                          // (ii) explicit KVS tombstone
        #expect(out[unknown.id] == .held(.metadataMissing))            // unknown: neither remove nor apply
        #expect(try await store.sourceSecrets(live.id) == nil)
        #expect(try await store.sourceSecrets(explicit.id) == nil)
        #expect(try await store.sourceSecrets(unknown.id)?.xtreamPassword == "pw")
    }

    // MARK: (c) request hold mid-apply

    @Test func requestsAreDeniedFromTheStartOfAnApplyUntilAdoptCompletes() async throws {
        let svc = service(local: InMemorySecretStore(), transport: InMemorySecretsTransport(cloud: InMemorySecretsCloud()))
        let source = F.xtream(server: "https://example.com:8080/new")
        let pair = kvs(F.xtream(id: source.id, server: "https://example.com:8080"))
        await svc.setConfig(ConfigStamps(pair), for: source.id)
        #expect(await svc.markValidated(ConfigStamps(pair), for: source.id))
        #expect(await svc.mayRequest(sourceID: source.id))  // open before the apply (older credentials, matching pair)
        let during = Box<Bool?>(nil)
        let record = F.live(source, secrets: SourceSecrets(xtreamPassword: "pw-new"), config: ConfigStamps(pair), stamp: F.st(100))

        let out = try await svc.receive([record], kvs: [source.id: pair]) { id, _, _ in
            during.set(await svc.mayRequest(sourceID: id))
            return true
        }
        guard case .applied = out[source.id] else { Issue.record("not applied"); return }
        #expect(during.get() == false)                                  // mid-apply: denied
        #expect(await svc.mayRequest(sourceID: source.id))              // after adopt: per binding
    }

    @Test func requestsAreAllowedAgainWhenTheApplyAbortsOrFails() async throws {
        let svc = service(local: InMemorySecretStore(), transport: InMemorySecretsTransport(cloud: InMemorySecretsCloud()))
        let source = F.xtream()
        let pair = kvs(source)
        await svc.setConfig(ConfigStamps(pair), for: source.id)
        await svc.markValidated(ConfigStamps(pair), for: source.id)
        let out = try await svc.receive([rec(source, pair, "pw", 100)], kvs: [source.id: pair]) { _, _, _ in
            throw SecretRecord.DecodingFailure.corrupt
        }
        #expect(out[source.id] == .failed)
        #expect(await svc.mayRequest(sourceID: source.id))
    }

    // MARK: (d) confirmed acks

    /// Accepts saves but stores nothing readable: the server "lost" or damaged the record.
    struct LyingTransport: SecretsTransport {
        let inner: InMemorySecretsTransport
        func save(_ record: SecretRecord) async throws -> SecretSaveOutcome { .saved }
        func fetch(_ sourceID: SourceID) async throws -> SecretRecord? { nil }
        func fetchAll() async throws -> [SecretRecord] { [] }
        func subscribe() async throws {}
        var remoteChanges: AsyncStream<Void> { inner.remoteChanges }
        var lastFailureCode: String? { inner.lastFailureCode }
    }

    @Test func anAckNeedsAReadableStoredRecordOtherwiseItStaysQueuedAndIsReported() async throws {
        let lying = LyingTransport(inner: InMemorySecretsTransport(cloud: InMemorySecretsCloud()))
        let outbox = SecretsOutbox(transport: lying)
        let source = F.xtream()
        await outbox.enqueue(F.live(source, secrets: SourceSecrets(), config: F.stamps(source, at: F.st(1)), stamp: F.st(10)))
        let result = await outbox.flush()
        #expect(result.flushed == 0 && result.unconfirmed == [source.id])
        #expect(await outbox.pendingCount == 1)

        let svc = service(local: InMemorySecretStore(), transport: lying)
        #expect(await svc.publish(secrets: SourceSecrets(), source: source, configStamps: F.stamps(source, at: F.st(1))) == .queued)
        #expect(await svc.pendingUploads == 1)
    }

    @Test func aReadableStoredRecordIsAcknowledged() async throws {
        let transport = InMemorySecretsTransport(cloud: InMemorySecretsCloud())
        let outbox = SecretsOutbox(transport: transport)
        let source = F.xtream()
        await outbox.enqueue(F.live(source, secrets: SourceSecrets(), config: F.stamps(source, at: F.st(1)), stamp: F.st(10)))
        let result = await outbox.flush()
        #expect(result.flushed == 1 && result.unconfirmed.isEmpty)
        #expect(await outbox.pendingCount == 0)
    }

    // MARK: (e) losers stay queued

    @Test func publishingBNeverDiscardsAsQueuedLoserAndItsWinnerStaysAvailable() async throws {
        let cloud = InMemorySecretsCloud()
        let phone = InMemorySecretsTransport(cloud: cloud), tv = InMemorySecretsTransport(cloud: cloud)
        let local = InMemorySecretStore()
        let svc = service(local: local, transport: phone)
        let a = F.xtream(), b = F.xtream()
        let ka = kvs(a), kb = kvs(b)
        let winnerA = F.live(a, secrets: SourceSecrets(xtreamPassword: "tv"), config: ConfigStamps(ka), stamp: F.st(900_000, 0, F.tv))
        _ = try await tv.save(winnerA)

        #expect(await svc.publish(secrets: SourceSecrets(xtreamPassword: "phone"), source: a, configStamps: ConfigStamps(ka)) == .superseded(winner: winnerA))
        let outB = await svc.publish(secrets: SourceSecrets(xtreamPassword: "b"), source: b, configStamps: ConfigStamps(kb))
        #expect(outB == .uploaded)                                  // B's result is separate
        #expect(await svc.pendingUploads == 1)                      // A's loser is still queued
        #expect(await svc.flush().superseded == [winnerA])          // winner still available
        #expect(try await phone.fetch(b.id)?.payload?.secrets.xtreamPassword == "b")

        // Applying the winner is what retires the loser.
        await svc.setConfig(ConfigStamps(ka), for: a.id)
        let out = try await svc.receive([winnerA], kvs: [a.id: ka], applyConnection: SecretFixtures.accept)
        guard case .applied = out[a.id] else { Issue.record("winner not applied"); return }
        #expect(await svc.pendingUploads == 0)
        #expect(try await local.sourceSecrets(a.id)?.xtreamPassword == "tv")
    }

    // MARK: (f) recording keeps the last projectable record

    private func xt(_ id: SourceID, _ server: String?, name: String = "P") -> Source {
        Source(id: id, name: name, kind: .xtream, xtreamServer: server.flatMap(URL.init(string:)), xtreamUsername: "u",
               addedAt: Date(timeIntervalSince1970: 1_700_000_000))
    }

    @Test func anEditIntoAnUnprojectableShapeLeavesTheKVSRecordByteIdentical() throws {
        let id = SourceID.new()
        let before = xt(id, "https://example.com:8080/panel")
        let doc = SourcesSyncDocument.seeded(from: [before], stamp: F.st(10))
        for server in ["ftp://example.com/panel", nil] {
            let after = xt(id, server, name: "Renamed")
            let edited = doc.recording(from: [before], to: [after], stamp: F.st(99))
            #expect(try SyncCoding.encode(edited) == SyncCoding.encode(doc))
        }
    }

    @Test func editsThatStayProjectableOrWereAlreadyUnprojectableStillRecord() throws {
        let id = SourceID.new()
        let a = xt(id, "https://example.com:8080/panel")
        let doc = SourcesSyncDocument.seeded(from: [a], stamp: F.st(10))
        let renamed = doc.recording(from: [a], to: [xt(id, "https://example.com:8080/panel", name: "New")], stamp: F.st(99))
        #expect(renamed.records[id]?.name.value == "New")

        let u1 = xt(id, nil), u2 = xt(id, nil, name: "Other")
        let udoc = SourcesSyncDocument.seeded(from: [u1], stamp: F.st(10))
        #expect(udoc.recording(from: [u1], to: [u2], stamp: F.st(99)).records[id]?.name.value == "Other")
    }
}
