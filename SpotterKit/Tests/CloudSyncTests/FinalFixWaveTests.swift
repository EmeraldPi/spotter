import Foundation
import SpotterModels
import Storage
import Testing

@testable import CloudSync

/// Final-review fix wave: remove() dequeues queued live records (C1), a newer-schema Sources domain keeps the
/// overrides verbatim (C2), a failed pass resolves payload-free (C3), unpublished local edits hold incoming
/// receives (I1), cancellation is re-checked before the first mutation after every await (I2), the watermark is
/// max-monotonic (I3), an absent remote never yields a tombstone (I4), and the engine's durability flag is observed.
@Suite struct FinalFixWaveServiceTests {
    typealias F = SecretFixtures
    typealias Box = SecretFixRound1Tests.Box
    typealias Latch = SecretFixRound4Tests.Latch

    /// A store whose read number `n` (1-based) can be held; counts writes.
    actor ReadGatedStore: SecretStore {
        private var items: [String: Data] = [:]
        private(set) var writes = 0
        private var reads = 0
        private var gates: [Int: Latch] = [:]
        func gate(read n: Int) -> Latch { let latch = Latch(); gates[n] = latch; return latch }
        func data(for account: String) async throws -> Data? {
            reads += 1
            if let latch = gates[reads] { await latch.wait() }
            return items[account]
        }
        func setData(_ data: Data?, for account: String) async throws {
            writes += 1
            items[account] = data
        }
        func storeIfAbsent(_ data: Data, for account: String) async throws -> Data { items[account] ?? data }
    }

    private func service(
        local: any SecretStore, transport: any SecretsTransport = InMemorySecretsTransport(cloud: InMemorySecretsCloud())
    ) -> SecretSyncService {
        let clock = Box<Int64>(5_000)
        return SecretSyncService(
            local: local, transport: transport, isSyncEnabled: { true },
            nextStamp: { let next = clock.get() + 1; clock.set(next); return F.st(next) })
    }

    private func kvs(_ source: Source, at millis: Int64 = 10) -> SourceSyncRecord {
        SourceSyncProjection.record(from: source, stamp: F.st(millis))
    }

    private func rec(_ source: Source, _ kvs: SourceSyncRecord, _ password: String, _ stamp: Int64) -> SecretRecord {
        F.live(source, secrets: SourceSecrets(xtreamPassword: password), config: ConfigStamps(kvs), stamp: F.st(stamp))
    }

    private func settle() async { for _ in 0..<200 { await Task.yield() } }

    // MARK: (a) C1 remove() dequeues queued live records

    @Test func aQueuedNeverUploadedRecordNeverUploadsAfterTheLocalOnlyDelete() async throws {
        let cloud = InMemorySecretsCloud()
        let transport = InMemorySecretsTransport(cloud: cloud)
        let svc = service(local: InMemorySecretStore(), transport: transport)
        let source = F.xtream()
        let pair = kvs(source)
        await svc.setConfig(ConfigStamps(pair), for: source.id)
        transport.setCondition(.offline)
        #expect(await svc.publish(secrets: SourceSecrets(xtreamPassword: "p"), source: source, configStamps: ConfigStamps(pair)) == .queued)
        #expect(await svc.pendingUploads == 1)

        #expect(try await svc.remove(sourceID: source.id, source: source) == .deletedLocalOnly)  // no upload proof
        #expect(await svc.pendingUploads == 0)

        transport.setCondition(.available)
        let saves = transport.saveCount
        let flushed = await svc.flush()
        #expect(flushed.confirmed.isEmpty && flushed.flushed == 0)
        #expect(transport.saveCount == saves)  // nothing was even attempted
        #expect(try await transport.fetch(source.id) == nil)
    }

    @Test func theTombstonePathStillTombstonesAndNeverUploadsTheQueuedLiveRecord() async throws {
        let cloud = InMemorySecretsCloud()
        let transport = InMemorySecretsTransport(cloud: cloud)
        let svc = service(local: InMemorySecretStore(), transport: transport)
        let source = F.xtream()
        let pair = kvs(source)
        await svc.setConfig(ConfigStamps(pair), for: source.id)
        #expect(await svc.publish(secrets: SourceSecrets(xtreamPassword: "p1"), source: source, configStamps: ConfigStamps(pair)) == .uploaded)
        transport.setCondition(.offline)
        #expect(await svc.publish(secrets: SourceSecrets(xtreamPassword: "p2"), source: source, configStamps: ConfigStamps(pair)) == .queued)

        #expect(try await svc.remove(sourceID: source.id, source: source) == .deletedAndTombstoned)
        #expect(await svc.pendingUploads == 1)  // only the tombstone is queued now
        transport.setCondition(.available)
        let flushed = await svc.flush()
        #expect(flushed.confirmedTombstones == [source.id])
        let stored = try #require(await transport.fetch(source.id))
        #expect(stored.isDeleted)  // the cloud holds the tombstone, never the second live record
    }

    // MARK: (d) I1 dirty hold

    @Test func aReceiveDuringAnUnpublishedLocalEditIsHeldAndAppliesAfterTheConfirmedUpload() async throws {
        let cloud = InMemorySecretsCloud()
        let transport = InMemorySecretsTransport(cloud: cloud)
        let local = InMemorySecretStore()
        let svc = service(local: local, transport: transport)
        let source = F.xtream()
        let pair = kvs(source)
        await svc.setConfig(ConfigStamps(pair), for: source.id)
        #expect(try await svc.commitValidated(secrets: SourceSecrets(xtreamPassword: "mine"), for: source.id, stamps: ConfigStamps(pair)))
        let incoming = rec(source, pair, "theirs", 900_000)

        // Blind-blind: our validated commit is unpublished, theirs arrives. Held, not adopted, not dropped.
        let held = try await svc.receive([incoming], kvs: [source.id: pair], applyConnection: F.accept)
        #expect(held[source.id] == .held(.localEditPending))
        #expect(try await local.sourceSecrets(source.id)?.xtreamPassword == "mine")
        let before = await svc.state

        // Our upload is confirmed: the same record, re-delivered, now applies.
        #expect(await svc.publish(secrets: SourceSecrets(xtreamPassword: "mine"), source: source, configStamps: ConfigStamps(pair)) == .uploaded)
        #expect(await svc.state.appliedStamps[source.id] != before.appliedStamps[source.id])
        let after = try await svc.receive([incoming], kvs: [source.id: pair], applyConnection: F.accept)
        guard case .applied = after[source.id] else { Issue.record("not applied after the confirmed upload: \(String(describing: after))"); return }
        #expect(try await local.sourceSecrets(source.id)?.xtreamPassword == "theirs")
    }

    @Test func aPublishWhoseRecordLostToANewerCloudWinnerDoesNotHoldTheWinnerForever() async throws {
        let cloud = InMemorySecretsCloud()
        let phone = InMemorySecretsTransport(cloud: cloud), tv = InMemorySecretsTransport(cloud: cloud)
        let svc = service(local: InMemorySecretStore(), transport: phone)
        let source = F.xtream()
        let pair = kvs(source)
        await svc.setConfig(ConfigStamps(pair), for: source.id)
        let winner = rec(source, pair, "tv", 900_000)
        _ = try await tv.save(winner)
        #expect(await svc.publish(secrets: SourceSecrets(xtreamPassword: "mine"), source: source, configStamps: ConfigStamps(pair)) == .superseded(winner: winner))
        let out = try await svc.receive([winner], kvs: [source.id: pair], applyConnection: F.accept)
        guard case .applied = out[source.id] else { Issue.record("winner must be received: \(String(describing: out))"); return }
    }

    // MARK: (e) I2 cancellation before the first mutation, after every await

    @Test func aReceiveCancelledDuringTheRollbackReadMakesNoWriteNoBindingChangeAndNoApplierCall() async throws {
        let store = ReadGatedStore()
        let svc = service(local: store)
        let source = F.xtream()
        let pair = kvs(source)
        await svc.setConfig(ConfigStamps(pair), for: source.id)
        let held = await store.gate(read: 1)
        let before = await svc.state
        let calls = Box<Int>(0)

        let task = Task {
            try await svc.receive([rec(source, pair, "remote", 100)], kvs: [source.id: pair]) { _, _, _ in
                calls.set(calls.get() + 1)
                return true
            }
        }
        while await held.entered == 0 { await Task.yield() }
        task.cancel()
        await held.open()

        #expect(try await task.value[source.id] == .ignored)
        #expect(await store.writes == 0)                  // no Keychain write
        #expect(calls.get() == 0)                         // no applier call
        #expect(await svc.state == before)                // no binding / watermark change
        #expect(await !svc.mayRequest(sourceID: source.id))
    }

    // MARK: (f) I3 max-monotonic watermark

    @Test func aNewerConfirmationLandingDuringAnOlderApplyIsNeverDowngraded() async throws {
        let store = ReadGatedStore()
        let transport = InMemorySecretsTransport(cloud: InMemorySecretsCloud())
        let svc = service(local: store, transport: transport)
        let source = F.xtream()
        let pair = kvs(source)
        await svc.setConfig(ConfigStamps(pair), for: source.id)
        let held = await store.gate(read: 1)

        let older = Task { try await svc.receive([rec(source, pair, "older", 100)], kvs: [source.id: pair], applyConnection: F.accept) }
        while await held.entered == 0 { await Task.yield() }
        // Meanwhile this device's own upload (stamp 5001) is confirmed: the watermark is now newer than the record.
        #expect(await svc.publish(secrets: SourceSecrets(xtreamPassword: "mine"), source: source, configStamps: ConfigStamps(pair)) == .uploaded)
        let watermark = try #require(await svc.state.appliedStamps[source.id])
        #expect(watermark == F.st(5_001))
        await held.open()

        #expect(try await older.value[source.id] == .ignored)           // the older result is ignored
        #expect(await svc.state.appliedStamps[source.id] == watermark)  // never downgraded
        #expect(await store.writes == 0)
    }

    @Test func anOlderRecordAfterANewerAppliedOneKeepsTheNewerWatermark() async throws {
        let svc = service(local: InMemorySecretStore())
        let source = F.xtream()
        let pair = kvs(source)
        await svc.setConfig(ConfigStamps(pair), for: source.id)
        guard case .applied = try await svc.receive([rec(source, pair, "new", 900_000)], kvs: [source.id: pair], applyConnection: F.accept)[source.id] else {
            Issue.record("first apply"); return
        }
        let older = try await svc.receive([rec(source, pair, "old", 100)], kvs: [source.id: pair], applyConnection: F.accept)
        if case .applied = older[source.id] { Issue.record("an older record must never be applied over a newer one") }
        #expect(await svc.state.appliedStamps[source.id] == F.st(900_000))
    }

    // MARK: (g) I4 absent remote: no tombstone without prior CloudKit write proof

    @Test func aNeverUploadedSourceDeletesLocallyWithNothingQueuedAndNoTombstone() async throws {
        let cloud = InMemorySecretsCloud()
        let transport = InMemorySecretsTransport(cloud: cloud)
        let svc = service(local: InMemorySecretStore(), transport: transport)
        let source = F.xtream()
        await svc.setConfig(ConfigStamps(kvs(source)), for: source.id)
        #expect(await svc.state.uploadedSources.isEmpty)

        #expect(try await svc.remove(sourceID: source.id, source: source) == .deletedLocalOnly)
        #expect(await svc.pendingUploads == 0)
        #expect(transport.saveCount == 0)
        #expect(try await transport.fetch(source.id) == nil)
        #expect(await svc.flush().confirmedTombstones.isEmpty)
        #expect(transport.saveCount == 0)
    }

    @Test func aLocalOnlyXtreamWithNoServerNeverEmitsATombstone() async throws {
        let transport = InMemorySecretsTransport(cloud: InMemorySecretsCloud())
        let svc = service(local: InMemorySecretStore(), transport: transport)
        let id = SourceID.new()
        let noServer = Source(id: id, name: "P", kind: .xtream, xtreamUsername: "u", addedAt: Date(timeIntervalSince1970: 1_700_000_000))
        await svc.setConfig(ConfigStamps(kvs(noServer)), for: id)
        #expect(await svc.publish(secrets: SourceSecrets(xtreamPassword: "pw"), source: noServer, configStamps: ConfigStamps(kvs(noServer))) == .skippedLocalOnly)
        #expect(try await svc.remove(sourceID: id, source: noServer) == .deletedLocalOnly)
        #expect(await svc.pendingUploads == 0 && transport.saveCount == 0)
    }
}

@MainActor
struct FinalFixWaveEngineTests {
    typealias F = SyncFixtures

    // MARK: (b) C2 newer-schema Sources domain: overrides verbatim, no pin tombstones

    @Test func aNewerSchemaSourcesDomainKeepsEveryLivePinAndExclusionAndDerivesNoPinTombstones() async throws {
        let cloud = InMemoryCloud(), clock = ClockBox()
        let s = F.source("S"), keep = F.source("Keep")
        let exclusion = GameExclusion(gameID: "g1", channelID: ChannelID(sourceID: s.id, key: "c"), createdAt: clock.date)
        var seed = F.snapshot(sources: [s, keep], pins: [F.pin("espn", s.id, "x")])
        seed.overrides.exclusions = [exclusion]
        let a = SyncTestDevice(cloud: cloud, id: F.devA, clock: clock, local: seed)
        let b = SyncTestDevice(cloud: cloud, id: F.devB, clock: clock)
        await a.start()
        cloud.deliverPending()
        await b.start()
        await SyncTestDevice.settle(cloud, [a, b])
        let future = Data(#"{"schema":99,"writer":"00000000-0000-0000-0000-0000000000C3","body":{"unknown":true}}"#.utf8)
        cloud.device().set(future, forKey: SyncKeys.sources)
        cloud.deliverPending()
        await a.drain()
        await b.drain()
        #expect(a.engine.availability == .problem(.newerSchema))

        // The local source is deleted (stored Sources document tombstones it), then a peer adds another pin for it.
        clock.advance(5)
        await a.edit {
            $0.sources.removeAll { $0.id == s.id }
            $0.deletedSources = [s.id]
        }
        clock.advance(5)
        await b.edit { $0.overrides.pins.append(F.pin("fox", s.id, "y")) }
        cloud.deliverPending()
        await a.drain()

        // Liveness is unknown: the projection keeps every pin verbatim (the peer's new one included) and the
        // exclusion; no pin tombstone is derived from any merge.
        #expect(Set(a.local.overrides.pins.map(\.networkKey)) == ["espn", "fox"])
        #expect(a.local.overrides.exclusions.map(\.gameID) == ["g1"])
        #expect(a.kvs.peek(SyncKeys.sources) == future)
        #expect(try #require(a.overridesDoc).pins.tombstones.isEmpty)
        #expect(try #require(b.overridesDoc).pins.tombstones.isEmpty)
        #expect(a.overridesDoc?.pins.live.count == 2)
    }

    // MARK: (c) C3 resolve on a failed pass

    @Test func resolveOnAFailedPassReturnsAvailabilityAndConflictsOnly() async throws {
        let cloud = InMemoryCloud(), clock = ClockBox()
        let s = F.source("Original")
        let a = SyncTestDevice(cloud: cloud, id: F.devA, clock: clock, local: F.snapshot(sources: [s]))
        let b = SyncTestDevice(cloud: cloud, id: F.devB, clock: clock)
        await a.start()
        cloud.deliverPending()
        await b.start()
        await SyncTestDevice.settle(cloud, [a, b])
        clock.advance(1)
        await b.edit { $0.sources[0].name = "First" }
        cloud.deliverPending()
        clock.advance(1)
        await a.edit { $0.sources[0].name = "Second" }
        let row = try #require(a.engine.conflicts.first)
        #expect(row.kept == "Second" && row.other == "First")

        cloud.quotaExceeded = true  // the resolve's push is rejected: the pass fails
        clock.advance(1)
        let outcome = try #require(await a.engine.resolve(row, useOther: true, local: { a.local }))
        #expect(outcome.sources == nil)
        #expect(outcome.sourceEffects.isEmpty)
        #expect(outcome.preferences == nil && outcome.overrides == nil)
        #expect(a.engine.availability == .problem(.quotaExceeded))

        // The committed document still holds the resolve: the retry delivers it.
        cloud.quotaExceeded = false
        let retry = try #require(await a.engine.refresh(local: { a.local }))
        a.apply(retry)
        #expect(a.local.sources.first?.name == "First")
    }

    // MARK: (h) M1 the durability flag is observable

    @Test func theDurabilityFlagTracksTheLastSave() async throws {
        let cloud = InMemoryCloud(), clock = ClockBox()
        let a = SyncTestDevice(cloud: cloud, id: F.devA, clock: clock, local: F.snapshot(favorites: [F.team("nba", "1")]))
        await a.start()
        #expect(!a.engine.durabilityFailedForTesting)
        let dir = a.file.deletingLastPathComponent()
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: dir.path) }
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: dir.path)  // every save fails
        clock.advance(5)
        await a.edit { $0.preferences.favoriteTeams.append(F.team("nba", "2")) }
        #expect(a.engine.durabilityFailedForTesting)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: dir.path)
        clock.advance(5)
        await a.edit { $0.preferences.favoriteTeams.append(F.team("nba", "3")) }
        #expect(!a.engine.durabilityFailedForTesting)
    }
}
