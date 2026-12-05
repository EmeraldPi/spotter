import Foundation
import SpotterModels
import Storage
import Testing

@testable import CloudSync

/// Fix round 5: source-scoped aborts, a required applier, upload-proven tombstones, honest validated commits,
/// discard-after-commit, cancellation against cached winners, restored pairs with idempotent `setConfig`, and
/// post-acquisition checks.
@Suite struct SecretFixRound5Tests {
    typealias F = SecretFixtures
    typealias Box = SecretFixRound1Tests.Box
    typealias Counter = SecretFixRound3Tests.Counter
    typealias Latch = SecretFixRound4Tests.Latch
    typealias GatedStore = SecretFixRound4Tests.GatedStore

    private func service(
        local: any SecretStore, transport: any SecretsTransport = InMemorySecretsTransport(cloud: InMemorySecretsCloud()),
        enabled: @escaping @Sendable () async -> Bool = { true }, state: SecretSyncState = SecretSyncState()
    ) -> SecretSyncService {
        let clock = Box<Int64>(5_000)
        return SecretSyncService(
            local: local, transport: transport, isSyncEnabled: enabled,
            nextStamp: { let next = clock.get() + 1; clock.set(next); return F.st(next) }, state: state)
    }

    private func kvs(_ source: Source, at millis: Int64 = 10) -> SourceSyncRecord {
        SourceSyncProjection.record(from: source, stamp: F.st(millis))
    }

    private func rec(_ source: Source, _ kvs: SourceSyncRecord, _ password: String, _ stamp: Int64) -> SecretRecord {
        F.live(source, secrets: SourceSecrets(xtreamPassword: password), config: ConfigStamps(kvs), stamp: F.st(stamp))
    }

    private func settle() async { for _ in 0..<200 { await Task.yield() } }

    // MARK: (a) abort scope

    @Test func aChangeOfAnotherSourceDuringAnApplyNeverAbortsIt() async throws {
        let store = GatedStore()
        let svc = service(local: store)
        let a = F.xtream(), b = F.xtream()
        let ka = kvs(a), kb = kvs(b)
        await svc.setConfig(ConfigStamps(ka), for: a.id)
        await svc.setConfig(ConfigStamps(kb), for: b.id)
        let out = try await svc.receive([rec(a, ka, "pa", 100)], kvs: [a.id: ka]) { _, _, _ in
            await svc.setConfig(ConfigStamps(kb.adopting(kvs(b, at: 60), server: true)), for: b.id)  // B changes mid-apply
            _ = try await svc.commitValidated(secrets: SourceSecrets(xtreamPassword: "b"), for: b.id, stamps: ConfigStamps(kb.adopting(kvs(b, at: 60), server: true)))
            return true
        }
        guard case .applied = out[a.id] else { Issue.record("A must complete: \(String(describing: out[a.id]))"); return }
        #expect(try await store.sourceSecrets(a.id)?.xtreamPassword == "pa")
        #expect(await svc.mayRequest(sourceID: a.id))
        #expect(await svc.state.appliedStamps[a.id] == F.st(100))
    }

    // (same-source change after the Keychain write: SecretFixRound4Tests.aSameSourceChangeAfterTheKeychainWrite…)

    // MARK: (b) required applier; declined = not applied

    @Test func aDeclinedApplierMarksNothingDequeuesNothingAndRestoresTheSecrets() async throws {
        let cloud = InMemorySecretsCloud()
        let phone = InMemorySecretsTransport(cloud: cloud), tv = InMemorySecretsTransport(cloud: cloud)
        let local = InMemorySecretStore()
        let svc = service(local: local, transport: phone)
        let source = F.xtream()
        let pair = kvs(source)
        await svc.setConfig(ConfigStamps(pair), for: source.id)
        try await local.setSourceSecrets(SourceSecrets(xtreamPassword: "mine"), for: source.id)
        let winner = rec(source, pair, "tv", 900_000)
        _ = try await tv.save(winner)
        #expect(await svc.publish(secrets: SourceSecrets(xtreamPassword: "mine"), source: source, configStamps: ConfigStamps(pair)) == .superseded(winner: winner))
        let before = await svc.state

        let out = try await svc.receive([winner], kvs: [source.id: pair]) { _, _, _ in false }
        #expect(out[source.id] == .declined)
        #expect(await svc.state == before)                                        // nothing marked
        #expect(await svc.pendingUploads == 1)                                    // loser retained
        #expect(await svc.flush().superseded == [winner])                         // its winner still known
        #expect(try await local.sourceSecrets(source.id)?.xtreamPassword == "mine")  // rolled back
    }

    // MARK: (c)/(i) recording keeps the whole old record for every unprojectable edit, kind-agnostic

    private func xt(_ id: SourceID, _ server: String?, name: String = "P", username: String? = "u") -> Source {
        Source(id: id, name: name, kind: .xtream, xtreamServer: server.flatMap(URL.init(string:)), xtreamUsername: username,
               addedAt: Date(timeIntervalSince1970: 1_700_000_000))
    }

    @Test func anM3UEditedIntoAnUnprojectableXtreamKeepsItsRecordByteIdenticalOnEveryEdit() throws {
        let id = SourceID.new()
        let m3u = Source(id: id, name: "List", kind: .m3u, addedAt: Date(timeIntervalSince1970: 1_700_000_000))
        let doc = SourcesSyncDocument.seeded(from: [m3u], stamp: F.st(10))
        let first = xt(id, nil, name: "Now Xtream")
        let afterFirst = doc.recording(from: [m3u], to: [first], stamp: F.st(20))
        let second = xt(id, "ftp://example.com/p", name: "Again", username: "someone")
        let afterSecond = afterFirst.recording(from: [first], to: [second], stamp: F.st(30))
        #expect(try SyncCoding.encode(afterFirst) == SyncCoding.encode(doc))
        #expect(try SyncCoding.encode(afterSecond) == SyncCoding.encode(doc))
        #expect(afterSecond.records[id]?.kind.value == .m3u)
    }

    @Test func aProjectableXtreamEditedIntoUnprojectableThenRenamedStaysByteIdentical() throws {
        let id = SourceID.new()
        let p = xt(id, "https://example.com:8080")
        let doc = SourcesSyncDocument.seeded(from: [p], stamp: F.st(10))
        let u1 = xt(id, nil), u2 = xt(id, nil, name: "Renamed", username: nil)
        let edited = doc.recording(from: [p], to: [u1], stamp: F.st(20)).recording(from: [u1], to: [u2], stamp: F.st(30))
        #expect(try SyncCoding.encode(edited) == SyncCoding.encode(doc))
    }

    // MARK: (d) commitValidated honesty

    @Test func aCommitWhoseSourceChangedAfterTheWriteReturnsFalseAndBlocksRequests() async throws {
        let store = GatedStore()
        let svc = service(local: store)
        let source = F.xtream()
        let pair = ConfigStamps(kvs(source))
        await svc.setConfig(pair, for: source.id)
        #expect(await svc.markValidated(pair, for: source.id))
        let write = await store.gate(write: 1)
        let commit = Task { try await svc.commitValidated(secrets: SourceSecrets(xtreamPassword: "v"), for: source.id, stamps: pair) }
        while await write.entered == 0 { await Task.yield() }
        await svc.setConfig(pair, for: source.id, localEdit: true)
        await write.open()
        #expect(try await commit.value == false)
        #expect(await !svc.mayRequest(sourceID: source.id))
        #expect(await svc.state.localIntentStamps.isEmpty)
    }

    // MARK: (e) discard only after the commit; ignored receives keep the queue

    @Test func ignoredHeldAndStaleReceivesPreserveTheQueueExactly() async throws {
        let cloud = InMemorySecretsCloud()
        let phone = InMemorySecretsTransport(cloud: cloud), tv = InMemorySecretsTransport(cloud: cloud)
        let store = GatedStore()
        let svc = service(local: store, transport: phone)
        let source = F.xtream()
        let pair = kvs(source)
        await svc.setConfig(ConfigStamps(pair), for: source.id)
        let winner = rec(source, pair, "tv", 900_000)
        _ = try await tv.save(winner)
        #expect(await svc.publish(secrets: SourceSecrets(xtreamPassword: "mine"), source: source, configStamps: ConfigStamps(pair)) == .superseded(winner: winner))

        // held: a pair mismatch
        let other = kvs(source, at: 77)
        #expect(try await svc.receive([winner], kvs: [source.id: other], applyConnection: F.accept)[source.id] == .ignored)
        // stale after the Keychain write
        let write = await store.gate(write: 1)
        let task = Task { try await svc.receive([winner], kvs: [source.id: pair], applyConnection: F.accept) }
        while await write.entered == 0 { await Task.yield() }
        await svc.setConfig(ConfigStamps(pair), for: source.id, localEdit: true)
        await write.open()
        #expect(try await task.value[source.id] == .ignored)

        #expect(await svc.pendingUploads == 1)
        #expect(await svc.flush().superseded == [winner])
        #expect(await svc.state.appliedStamps[source.id] == nil)
    }

    // MARK: (f) cancellation against a cached winner

    @Test func aCachedLiveWinnerNewerThanTheTombstoneCancelsItWithoutANetworkCall() async throws {
        let cloud = InMemorySecretsCloud()
        let phone = InMemorySecretsTransport(cloud: cloud), tv = InMemorySecretsTransport(cloud: cloud)
        let svc = service(local: InMemorySecretStore(), transport: phone)
        let source = F.xtream()
        let pair = kvs(source)
        await svc.setConfig(ConfigStamps(pair), for: source.id)
        #expect(await svc.publish(secrets: SourceSecrets(xtreamPassword: "p1"), source: source, configStamps: ConfigStamps(pair)) == .uploaded)
        let winner = rec(source, pair, "tv", 900_000)
        _ = try await tv.save(winner)
        #expect(await svc.publish(secrets: SourceSecrets(xtreamPassword: "p2"), source: source, configStamps: ConfigStamps(pair)) == .superseded(winner: winner))
        let saves = phone.saveCount

        #expect(try await svc.remove(sourceID: source.id, source: source) == .deletedTombstoneCancelled)
        #expect(phone.saveCount == saves)  // decided against the cached winner
        #expect(await svc.pendingUploads == 0)
        let again = await svc.flush()
        #expect(again.superseded.isEmpty && again.cancelledTombstones.isEmpty)
        #expect(phone.saveCount == saves)  // no retry loop
        #expect(try await phone.fetch(source.id) == winner)
    }

    // MARK: (g) restored pairs, idempotent setConfig, same-stamp replay

    @Test func aRestartWithTheSamePairKeepsTheBindingValid() async throws {
        let local = InMemorySecretStore()
        let source = F.xtream()
        let pair = ConfigStamps(kvs(source))
        let first = service(local: local)
        await first.setConfig(pair, for: source.id)
        #expect(try await first.commitValidated(secrets: SourceSecrets(xtreamPassword: "v"), for: source.id, stamps: pair))
        let persisted = try JSONDecoder().decode(SecretSyncState.self, from: JSONEncoder().encode(await first.state))
        #expect(persisted.configPairs[source.id] == pair)

        let second = service(local: local, state: persisted)
        #expect(await second.mayRequest(sourceID: source.id))
        await second.setConfig(pair, for: source.id)  // the coordinator replays the same metadata
        #expect(await second.mayRequest(sourceID: source.id))
        #expect(await second.state == persisted)
    }

    @Test func aReplayOfTheLastConfirmedRecordBindsWhenTheBindingIsNotSatisfied() async throws {
        let local = InMemorySecretStore()
        let svc = service(local: local)
        let source = F.xtream()
        let pair = kvs(source)
        await svc.setConfig(ConfigStamps(pair), for: source.id)
        let record = rec(source, pair, "remote", 100)
        guard case .applied = try await svc.receive([record], kvs: [source.id: pair], applyConnection: F.accept)[source.id] else {
            Issue.record("first apply"); return
        }
        await svc.setConfig(ConfigStamps(pair), for: source.id, localEdit: true)
        #expect(await !svc.mayRequest(sourceID: source.id))
        guard case .applied = try await svc.receive([record], kvs: [source.id: pair], applyConnection: F.accept)[source.id] else {
            Issue.record("the same-stamp replay must bind, not only fill"); return
        }
        #expect(await svc.mayRequest(sourceID: source.id))
    }

    // MARK: (h) checks after the lock is acquired

    @Test func aWaiterCancelledWhileWaitingWritesNothing() async throws {
        let store = GatedStore()
        let svc = service(local: store)
        let source = F.xtream()
        let pair = kvs(source)
        await svc.setConfig(ConfigStamps(pair), for: source.id)
        let latch = Latch()
        let first = Task {
            try await svc.receive([rec(source, pair, "first", 100)], kvs: [source.id: pair]) { _, _, _ in await latch.wait(); return true }
        }
        while await latch.entered == 0 { await Task.yield() }
        let second = Task { try await svc.receive([rec(source, pair, "second", 200)], kvs: [source.id: pair], applyConnection: F.accept) }
        let commit = Task { try await svc.commitValidated(secrets: SourceSecrets(xtreamPassword: "c"), for: source.id, stamps: ConfigStamps(pair)) }
        await settle()
        second.cancel()
        commit.cancel()
        await latch.open()
        _ = try await first.value

        #expect(try await second.value[source.id] == .ignored)
        #expect(try await commit.value == false)
        #expect(await store.writes == 1)  // only the first apply
        #expect(try await store.sourceSecrets(source.id)?.xtreamPassword == "first")
    }

    @Test func consentRevokedWhileWaitingWritesNothing() async throws {
        let store = GatedStore()
        let consent = Box<Bool>(true)
        let svc = service(local: store, enabled: { consent.get() })
        let source = F.xtream()
        let pair = kvs(source)
        await svc.setConfig(ConfigStamps(pair), for: source.id)
        let latch = Latch()
        let first = Task {
            try await svc.receive([rec(source, pair, "first", 100)], kvs: [source.id: pair]) { _, _, _ in await latch.wait(); return true }
        }
        while await latch.entered == 0 { await Task.yield() }
        let second = Task { try await svc.receive([rec(source, pair, "second", 200)], kvs: [source.id: pair], applyConnection: F.accept) }
        await settle()
        consent.set(false)
        await latch.open()
        _ = try await first.value

        #expect(try await second.value[source.id] == .syncOff)
        #expect(await store.writes == 1)
    }
}
