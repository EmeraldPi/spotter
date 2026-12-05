import Foundation
import SpotterModels
import Storage
import Testing

@testable import CloudSync

/// Fix round 4: every mutation path fenced (rollback and post-discard success), a local fencing generation in the
/// binding, tombstone cancellation by a newer live record, per-source mutual exclusion, watermark discipline and
/// stamp-equality acknowledgements.
@Suite struct SecretFixRound4Tests {
    typealias F = SecretFixtures
    typealias Gate = SecretFixRound1Tests.Gate
    typealias Box = SecretFixRound1Tests.Box
    typealias Counter = SecretFixRound3Tests.Counter

    /// A multi-waiter latch: every `wait()` is counted and suspends until `open()`.
    actor Latch {
        private var waiting: [CheckedContinuation<Void, Never>] = []
        private(set) var entered = 0
        private var isOpen = false
        func wait() async {
            entered += 1
            if !isOpen { await withCheckedContinuation { waiting.append($0) } }
        }
        func open() {
            isOpen = true
            waiting.forEach { $0.resume() }
            waiting = []
        }
    }

    /// Counts writes; write number `n` (1-based) can be held on its own latch and/or made to throw.
    actor GatedStore: SecretStore {
        private var items: [String: Data] = [:]
        private(set) var writes = 0
        private var gates: [Int: Latch] = [:]
        private var failing: Set<Int> = []
        func gate(write n: Int) -> Latch { let latch = Latch(); gates[n] = latch; return latch }
        func fail(write n: Int) { failing.insert(n) }
        func data(for account: String) async throws -> Data? { items[account] }
        func setData(_ data: Data?, for account: String) async throws {
            writes += 1
            let n = writes
            if let latch = gates[n] { await latch.wait() }
            if failing.contains(n) { throw KeychainError(status: -1) }
            items[account] = data
        }
        func storeIfAbsent(_ data: Data, for account: String) async throws -> Data { items[account] ?? data }
    }

    private func service(
        local: any SecretStore, transport: any SecretsTransport = InMemorySecretsTransport(cloud: InMemorySecretsCloud()),
        enabled: @escaping @Sendable () async -> Bool = { true },
        nextStamp: (@Sendable () async -> SyncStamp)? = nil
    ) -> SecretSyncService {
        let clock = Box<Int64>(5_000)
        return SecretSyncService(
            local: local, transport: transport, isSyncEnabled: enabled,
            nextStamp: nextStamp ?? { let next = clock.get() + 1; clock.set(next); return F.st(next) })
    }

    private func kvs(_ source: Source, at millis: Int64 = 10) -> SourceSyncRecord {
        SourceSyncProjection.record(from: source, stamp: F.st(millis))
    }

    private func rec(_ source: Source, _ kvs: SourceSyncRecord, _ password: String, _ stamp: Int64) -> SecretRecord {
        F.live(source, secrets: SourceSecrets(xtreamPassword: password), config: ConfigStamps(kvs), stamp: F.st(stamp))
    }

    private func settle() async { for _ in 0..<200 { await Task.yield() } }

    // MARK: (a) every mutation path fenced

    @Test func aRollbackRacingANewerValidationLeavesTheNewerBindingIntact() async throws {
        let store = GatedStore()
        let svc = service(local: store)
        let source = F.xtream()
        let old = kvs(source), new = old.adopting(kvs(source, at: 70), server: true)
        await svc.setConfig(ConfigStamps(old), for: source.id)
        await svc.markValidated(ConfigStamps(old), for: source.id)
        let restore = await store.gate(write: 2)  // write 1 = the apply, write 2 = the rollback
        await store.fail(write: 2)                 // and the rollback itself fails

        let receive = Task {
            try await svc.receive([rec(source, old, "remote", 100)], kvs: [source.id: old]) { _, _, _ in
                throw SecretRecord.DecodingFailure.corrupt
            }
        }
        while await restore.entered == 0 { await Task.yield() }
        await svc.setConfig(ConfigStamps(new), for: source.id)
        let validate = Task { await svc.markValidated(ConfigStamps(new), for: source.id) }
        await settle()
        await restore.open()

        #expect(try await receive.value[source.id] == .ignored)
        #expect(await validate.value)
        let state = await svc.state
        #expect(state.binding.credential[source.id] == ConfigStamps(new).revision)  // never cleared by the rollback
        #expect(state.appliedStamps.isEmpty)
        #expect(await svc.mayRequest(sourceID: source.id))
    }

    @Test func aRollbackAfterANewerValidatedCommitRestoresNothingAndKeepsItsSecrets() async throws {
        let store = GatedStore()
        let svc = service(local: store)
        let source = F.xtream()
        let old = kvs(source), new = old.adopting(kvs(source, at: 70), server: true)
        await svc.setConfig(ConfigStamps(old), for: source.id)
        let adopt = Latch()
        let receive = Task {
            try await svc.receive([rec(source, old, "remote", 100)], kvs: [source.id: old]) { _, _, _ in
                await adopt.wait()
                throw SecretRecord.DecodingFailure.corrupt
            }
        }
        while await adopt.entered == 0 { await Task.yield() }
        await svc.setConfig(ConfigStamps(new), for: source.id)
        let commit = Task {
            try await svc.commitValidated(secrets: SourceSecrets(xtreamPassword: "validated"), for: source.id, stamps: ConfigStamps(new))
        }
        await settle()
        await adopt.open()

        #expect(try await receive.value[source.id] == .ignored)
        #expect(try await commit.value)
        #expect(await store.writes == 2)  // the apply and the validated commit; no rollback write
        #expect(try await store.sourceSecrets(source.id)?.xtreamPassword == "validated")
        #expect(await svc.state.binding.credential[source.id] == ConfigStamps(new).revision)
        #expect(await svc.mayRequest(sourceID: source.id))
    }

    @Test func aSameSourceChangeAfterTheKeychainWriteInvalidatesTheBindingAndNeverAdopts() async throws {
        let store = GatedStore()
        let svc = service(local: store)
        let source = F.xtream()
        let pair = kvs(source)
        await svc.setConfig(ConfigStamps(pair), for: source.id)
        #expect(await svc.markValidated(ConfigStamps(pair), for: source.id))
        let write = await store.gate(write: 1)
        let adopts = Counter()
        let task = Task {
            try await svc.receive([rec(source, pair, "remote", 100)], kvs: [source.id: pair]) { _, _, _ in adopts.bump(); return true }
        }
        while await write.entered == 0 { await Task.yield() }
        await svc.setConfig(ConfigStamps(pair), for: source.id, localEdit: true)  // path-only edit
        await write.open()

        #expect(try await task.value[source.id] == .ignored)
        #expect(adopts.value == 0)
        let state = await svc.state
        #expect(state.binding.credential[source.id] == nil)            // explicitly invalidated
        #expect(state.binding.credentialGeneration[source.id] == -1)
        #expect(state.appliedStamps.isEmpty)
        #expect(await !svc.mayRequest(sourceID: source.id))

        guard case .applied = try await svc.receive([rec(source, pair, "remote", 100)], kvs: [source.id: pair], applyConnection: F.accept)[source.id] else {
            Issue.record("a fresh apply should succeed"); return
        }
        #expect(await svc.mayRequest(sourceID: source.id))
    }

    // MARK: (b) local fencing generation

    @Test func aPathOnlyEditRacingAReceiveAbortsWithNoWritesAndDeniesRequestsUntilAFreshApply() async throws {
        let store = GatedStore()
        let gate = Gate()
        let svc = service(local: store, enabled: { await gate.pass() })
        let source = F.xtream()
        let pair = kvs(source)
        await svc.setConfig(ConfigStamps(pair), for: source.id)
        #expect(await svc.markValidated(ConfigStamps(pair), for: source.id))
        let adopts = Counter()
        let task = Task {
            try await svc.receive([rec(source, pair, "remote", 100)], kvs: [source.id: pair]) { _, _, _ in adopts.bump(); return true }
        }
        while await gate.entered == 0 { await Task.yield() }
        await svc.setConfig(ConfigStamps(pair), for: source.id, localEdit: true)  // same stamps: a path-only edit
        await gate.open()

        #expect(try await task.value[source.id] == .ignored)
        #expect(await store.writes == 0)
        #expect(adopts.value == 0)
        #expect(await !svc.mayRequest(sourceID: source.id))  // the old binding no longer counts

        let again = try await svc.receive([rec(source, pair, "remote", 100)], kvs: [source.id: pair]) { _, _, _ in true }
        guard case .applied = again[source.id] else { Issue.record("fresh apply"); return }
        #expect(await svc.mayRequest(sourceID: source.id))
    }

    @Test func aPathOnlyEditMidApplyKeepsRequestsDeniedAfterTheHoldIsReleased() async throws {
        let svc = service(local: GatedStore())
        let source = F.xtream()
        let pair = kvs(source)
        await svc.setConfig(ConfigStamps(pair), for: source.id)
        #expect(await svc.markValidated(ConfigStamps(pair), for: source.id))
        let out = try await svc.receive([rec(source, pair, "remote", 100)], kvs: [source.id: pair]) { id, _, _ in
            await svc.setConfig(ConfigStamps(pair), for: id, localEdit: true)
            return true
        }
        #expect(out[source.id] == .ignored)
        #expect(await !svc.mayRequest(sourceID: source.id))
    }

    // MARK: (c) tombstones against a newer live record

    @Test func aStrictlyNewerLiveRemoteRecordCancelsTheTombstoneWithoutARetryLoop() async throws {
        let cloud = InMemorySecretsCloud()
        let phone = InMemorySecretsTransport(cloud: cloud), tv = InMemorySecretsTransport(cloud: cloud)
        let local = InMemorySecretStore()
        let svc = service(local: local, transport: phone)
        let source = F.xtream()
        let pair = kvs(source)
        try await local.setSourceSecrets(SourceSecrets(xtreamPassword: "pw"), for: source.id)
        await svc.setConfig(ConfigStamps(pair), for: source.id)
        #expect(await svc.publish(secrets: SourceSecrets(xtreamPassword: "pw"), source: source, configStamps: ConfigStamps(pair)) == .uploaded)
        let newer = rec(source, pair, "tv", 900_000)
        _ = try await tv.save(newer)

        #expect(try await svc.remove(sourceID: source.id, source: source) == .deletedTombstoneCancelled)
        #expect(await svc.pendingUploads == 0)
        #expect(try await phone.fetch(source.id) == newer)  // the live record stands
        #expect(try await local.sourceSecrets(source.id) == nil)
        let savesBefore = phone.saveCount
        let again = await svc.flush()
        #expect(again.superseded.isEmpty && again.cancelledTombstones.isEmpty)
        #expect(phone.saveCount == savesBefore)  // nothing retried
    }

    @Test func anOlderOrAbsentRemoteRecordStillGetsTheTombstone() async throws {
        for seedOlder in [true, false] {
            let cloud = InMemorySecretsCloud()
            let phone = InMemorySecretsTransport(cloud: cloud)
            let svc = service(local: InMemorySecretStore(), transport: phone)
            let source = F.xtream()
            let pair = kvs(source)
            await svc.setConfig(ConfigStamps(pair), for: source.id)
            if seedOlder { _ = try await phone.save(rec(source, pair, "old", 100)) }
            #expect(await svc.publish(secrets: SourceSecrets(xtreamPassword: "pw"), source: source, configStamps: ConfigStamps(pair)) == .uploaded)
            #expect(await svc.state.uploadedSources.contains(source.id))

            #expect(try await svc.remove(sourceID: source.id, source: source) == .deletedAndTombstoned)
            #expect(try await phone.fetch(source.id)?.isDeleted == true)
            #expect(await svc.pendingUploads == 0)
            #expect(await svc.state.appliedStamps[source.id] != nil)  // confirmed tombstone
            #expect(await !svc.state.uploadedSources.contains(source.id))
        }
    }

    /// Round 5 (c): a never-uploaded local-only source writes no tombstone at all, even when another device holds a
    /// record for the ID.
    @Test func aNeverUploadedLocalOnlyDeleteWritesNoTombstone() async throws {
        let cloud = InMemorySecretsCloud()
        let phone = InMemorySecretsTransport(cloud: cloud), tv = InMemorySecretsTransport(cloud: cloud)
        let svc = service(local: InMemorySecretStore(), transport: phone)
        let id = SourceID.new()
        let local = Source(id: id, name: "P", kind: .xtream, xtreamServer: nil, xtreamUsername: "u",
                           addedAt: Date(timeIntervalSince1970: 1_700_000_000))
        let typedElsewhere = F.xtream(id: id)
        _ = try await tv.save(rec(typedElsewhere, kvs(typedElsewhere), "tv", 900_000))

        #expect(try await svc.remove(sourceID: id, source: local) == .deletedLocalOnly)
        #expect(phone.saveCount == 0)
        #expect(await svc.pendingUploads == 0)
        #expect(try await phone.fetch(id)?.isDeleted == false)
    }

    // MARK: (d) per-source mutual exclusion

    @Test func twoConcurrentReceivesForOneSourceSerializeToTheSameEndState() async throws {
        let store = GatedStore()
        let svc = service(local: store)
        let source = F.xtream()
        let pair = kvs(source)
        await svc.setConfig(ConfigStamps(pair), for: source.id)
        let record = rec(source, pair, "remote", 100)
        let latch = Latch()
        let inside = Box<Int>(0), most = Box<Int>(0)
        let apply: SecretSyncService.ConnectionApplier = { _, _, _ in
            inside.set(inside.get() + 1)
            most.set(max(most.get(), inside.get()))
            await latch.wait()
            inside.set(inside.get() - 1)
            return true
        }
        let first = Task { try await svc.receive([record], kvs: [source.id: pair], applyConnection: apply) }
        while await latch.entered == 0 { await Task.yield() }
        let second = Task { try await svc.receive([record], kvs: [source.id: pair], applyConnection: apply) }
        await settle()
        #expect(await latch.entered == 1)  // the second waits for the source
        #expect(await !svc.mayRequest(sourceID: source.id))
        await latch.open()
        let outcomes = [try await first.value[source.id], try await second.value[source.id]]

        #expect(most.get() == 1)
        #expect(await store.writes == 1)
        #expect(outcomes.filter { if case .applied = $0 { true } else { false } }.count == 1)
        #expect(outcomes.contains(.ignored))
        #expect(try await store.sourceSecrets(source.id)?.xtreamPassword == "remote")
        #expect(await svc.state.appliedStamps[source.id] == record.stamp)
        #expect(await svc.mayRequest(sourceID: source.id))
    }

    @Test func concurrentValidatedCommitsNeverReleaseEachOthersHold() async throws {
        let store = GatedStore()
        let svc = service(local: store)
        let source = F.xtream()
        let pair = ConfigStamps(kvs(source))
        await svc.setConfig(pair, for: source.id)
        #expect(await svc.markValidated(pair, for: source.id))
        let w1 = await store.gate(write: 1), w2 = await store.gate(write: 2)

        let a = Task { try await svc.commitValidated(secrets: SourceSecrets(xtreamPassword: "a"), for: source.id, stamps: pair) }
        while await w1.entered == 0 { await Task.yield() }
        let b = Task { try await svc.commitValidated(secrets: SourceSecrets(xtreamPassword: "b"), for: source.id, stamps: pair) }
        await settle()
        await w1.open()
        #expect(try await a.value == false)  // B's commit superseded A's
        while await w2.entered == 0 { await Task.yield() }
        #expect(await !svc.mayRequest(sourceID: source.id))  // B still holds the source after A finished
        await w2.open()
        #expect(try await b.value)
        #expect(try await store.sourceSecrets(source.id)?.xtreamPassword == "b")
        #expect(await svc.mayRequest(sourceID: source.id))
    }

    @Test func theFloorNeverAdvancesAcrossAConfigChangeDuringTheStampAwait() async throws {
        let gate = Gate()
        let clock = Box<Int64>(5_000)
        let svc = service(local: GatedStore(), nextStamp: {
            _ = await gate.pass()
            let next = clock.get() + 1; clock.set(next); return F.st(next)
        })
        let source = F.xtream()
        let pair = ConfigStamps(kvs(source))
        await svc.setConfig(pair, for: source.id)
        let commit = Task { try await svc.commitValidated(secrets: SourceSecrets(xtreamPassword: "v"), for: source.id, stamps: pair) }
        while await gate.entered == 0 { await Task.yield() }
        await svc.setConfig(pair, for: source.id, localEdit: true)
        await gate.open()
        #expect(try await commit.value == false)  // round 5 (d): a failed final fence is reported, never "current"
        let state = await svc.state
        #expect(state.localIntentStamps.isEmpty && state.appliedStamps.isEmpty)
        #expect(state.binding.credential[source.id] == nil)
        #expect(await !svc.mayRequest(sourceID: source.id))
    }

    @Test func aPublishWhoseSourceChangedDuringTheStampAwaitQueuesNothing() async throws {
        let gate = Gate()
        let transport = InMemorySecretsTransport(cloud: InMemorySecretsCloud())
        let svc = service(local: GatedStore(), transport: transport, nextStamp: { _ = await gate.pass(); return F.st(6_000) })
        let source = F.xtream()
        let pair = ConfigStamps(kvs(source))
        await svc.setConfig(pair, for: source.id)
        let publish = Task { await svc.publish(secrets: SourceSecrets(xtreamPassword: "p"), source: source, configStamps: pair) }
        while await gate.entered == 0 { await Task.yield() }
        await svc.setConfig(pair, for: source.id, localEdit: true)
        await gate.open()
        #expect(await publish.value == .aborted)
        #expect(await svc.pendingUploads == 0)
        #expect(transport.saveCount == 0)
        #expect(await svc.state.appliedStamps.isEmpty)
    }

    // MARK: (e) recording and watermark discipline

    private func xt(_ id: SourceID, _ server: String?, name: String = "P", username: String = "u") -> Source {
        Source(id: id, name: name, kind: .xtream, xtreamServer: server.flatMap(URL.init(string:)), xtreamUsername: username,
               addedAt: Date(timeIntervalSince1970: 1_700_000_000))
    }

    @Test func everyLaterUnprojectableEditAlsoKeepsTheWholeOldRecordByteIdentical() throws {
        let id = SourceID.new()
        let projectable = xt(id, "https://example.com:8080/panel")
        let doc = SourcesSyncDocument.seeded(from: [projectable], stamp: F.st(10))
        let first = xt(id, nil, name: "Renamed")
        let afterFirst = doc.recording(from: [projectable], to: [first], stamp: F.st(20))
        let second = xt(id, "ftp://example.com/x", name: "Again", username: "someone-else")
        let afterSecond = afterFirst.recording(from: [first], to: [second], stamp: F.st(30))
        #expect(try SyncCoding.encode(afterFirst) == SyncCoding.encode(doc))
        #expect(try SyncCoding.encode(afterSecond) == SyncCoding.encode(doc))
    }

    @Test func validationNeverCountsAsSyncedStateForALocalOnlyDelete() async throws {
        let transport = InMemorySecretsTransport(cloud: InMemorySecretsCloud())
        let svc = service(local: InMemorySecretStore(), transport: transport)
        let id = SourceID.new()
        let local = xt(id, nil)
        let pair = ConfigStamps(kvs(local))
        await svc.setConfig(pair, for: id)
        #expect(try await svc.commitValidated(secrets: SourceSecrets(xtreamPassword: "v"), for: id, stamps: pair))
        #expect(await svc.state.appliedStamps.isEmpty)
        await svc.setConfig(nil, for: id)  // metadata forgotten
        #expect(try await svc.remove(sourceID: id, source: local) == .deletedLocalOnly)
        #expect(transport.saveCount == 0)
    }

    @Test func anUnconfirmedUploadNeverMovesTheWatermark() async throws {
        let lying = SecretFixRound3Tests.LyingTransport(inner: InMemorySecretsTransport(cloud: InMemorySecretsCloud()))
        let svc = service(local: InMemorySecretStore(), transport: lying)
        let source = F.xtream()
        #expect(await svc.publish(secrets: SourceSecrets(xtreamPassword: "p"), source: source, configStamps: F.stamps(source, at: F.st(1))) == .queued)
        #expect(await svc.state.appliedStamps.isEmpty)
    }

    // MARK: (f) confirmation needs stamp equality

    /// Saves through `inner`, then lets another device write `newer` before the read-back.
    struct RacingTransport: SecretsTransport {
        let inner: InMemorySecretsTransport
        let other: InMemorySecretsTransport
        let newer: SecretRecord
        func save(_ record: SecretRecord) async throws -> SecretSaveOutcome {
            let outcome = try await inner.save(record)
            _ = try await other.save(newer)
            return outcome
        }
        func fetch(_ sourceID: SourceID) async throws -> SecretRecord? { try await inner.fetch(sourceID) }
        func fetchAll() async throws -> [SecretRecord] { try await inner.fetchAll() }
        func subscribe() async throws {}
        var remoteChanges: AsyncStream<Void> { inner.remoteChanges }
        var lastFailureCode: String? { inner.lastFailureCode }
    }

    @Test func aNewerRecordOnReadBackIsAConflictNotAConfirmation() async throws {
        let cloud = InMemorySecretsCloud()
        let source = F.xtream()
        let pair = kvs(source)
        let winner = rec(source, pair, "tv", 900_000)
        let racing = RacingTransport(
            inner: InMemorySecretsTransport(cloud: cloud), other: InMemorySecretsTransport(cloud: cloud), newer: winner)

        let outbox = SecretsOutbox(transport: racing)
        await outbox.enqueue(rec(source, pair, "phone", 50))
        let result = await outbox.flush()
        #expect(result.flushed == 0 && result.confirmed.isEmpty)
        #expect(result.superseded == [winner])
        #expect(await outbox.pendingCount == 1)  // the loser stays queued

        let local = InMemorySecretStore()
        let svc = service(local: local, transport: racing)
        await svc.setConfig(ConfigStamps(pair), for: source.id)
        #expect(await svc.publish(secrets: SourceSecrets(xtreamPassword: "phone"), source: source, configStamps: ConfigStamps(pair)) == .superseded(winner: winner))
        #expect(await svc.state.appliedStamps.isEmpty)
        #expect(await svc.pendingUploads == 1)
        guard case .applied = try await svc.receive([winner], kvs: [source.id: pair]) { _, _, _ in true }[source.id] else {
            Issue.record("winner applies"); return
        }
        #expect(await svc.pendingUploads == 0)
        #expect(try await local.sourceSecrets(source.id)?.xtreamPassword == "tv")
    }
}
