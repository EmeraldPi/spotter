import Foundation
import SpotterModels
import Testing

@testable import CloudSync
@testable import Storage

/// Shared fixtures for the secrets tests.
enum SecretFixtures {
    static let phone = DeviceID(rawValue: UUID(uuidString: "AAAAAAAA-0000-0000-0000-000000000001")!)
    static let tv = DeviceID(rawValue: UUID(uuidString: "BBBBBBBB-0000-0000-0000-000000000002")!)

    static func st(_ millis: Int64, _ counter: UInt32 = 0, _ device: DeviceID = phone) -> SyncStamp {
        SyncStamp(millis: millis, counter: counter, device: device)
    }

    static func xtream(
        id: SourceID = .new(), server: String = "https://example.com:8080", username: String? = "alice"
    ) -> Source {
        Source(
            id: id, name: "Panel", kind: .xtream, xtreamServer: URL(string: server), xtreamUsername: username,
            addedAt: Date(timeIntervalSince1970: 1_700_000_000))
    }

    static func m3u(id: SourceID = .new()) -> Source {
        Source(id: id, name: "List", kind: .m3u, addedAt: Date(timeIntervalSince1970: 1_700_000_000))
    }

    /// An applier that accepts every connection (callers that do not model the local source).
    static let accept: SecretSyncService.ConnectionApplier = { _, _, _ in true }

    static func stamps(_ source: Source, at stamp: SyncStamp) -> ConfigStamps {
        ConfigStamps(SourceSyncProjection.record(from: source, stamp: stamp))
    }

    static func live(
        _ source: Source, secrets: SourceSecrets, config: ConfigStamps, stamp: SyncStamp
    ) -> SecretRecord {
        .live(sourceID: source.id, payload: SecretPayload.make(secrets: secrets, source: source)!, configStamps: config, stamp: stamp)
    }
}

@Suite struct SecretRecordSchemaTests {
    typealias F = SecretFixtures

    static let xtreamSecrets = SourceSecrets(xtreamPassword: "pw-CANARY-1")
    static let m3uSecrets = SourceSecrets(
        m3uURL: URL(string: "https://example.com/get.m3u?token=CANARY-2"),
        guideOverrideURL: URL(string: "https://example.com/guide.xml?key=CANARY-3"))

    @Test func recordTypeAndKeysMatchTheDeployedSchema() {
        #expect(SecretRecord.recordType == "SpotterSourceSecret")
        #expect(SecretRecordFields.plainKeys == ["sourceID", "configStamp", "stamp", "deleted"])
        #expect(SecretRecordFields.encryptedKeys == ["payload"])
        #expect(Set(SecretRecordFields.plainKeys).isDisjoint(with: SecretRecordFields.encryptedKeys))
    }

    @Test func xtreamAndM3UPayloadsRoundTripThroughTheEncryptedField() throws {
        for (source, secrets) in [(F.xtream(), Self.xtreamSecrets), (F.m3u(), Self.m3uSecrets)] {
            let record = F.live(source, secrets: secrets, config: F.stamps(source, at: F.st(10)), stamp: F.st(20))
            let fields = try record.fields()
            let decoded = try SecretRecord(fields: fields)
            #expect(decoded == record)
            #expect(decoded.payload?.secrets == secrets)
        }
    }

    @Test func secretsAppearOnlyInTheEncryptedPayloadNeverInAPlainField() throws {
        let source = F.xtream()
        let record = F.live(source, secrets: Self.xtreamSecrets, config: F.stamps(source, at: F.st(1)), stamp: F.st(2))
        let m3u = F.live(F.m3u(), secrets: Self.m3uSecrets, config: F.stamps(F.m3u(), at: F.st(1)), stamp: F.st(2))
        for (r, canaries) in [(record, ["CANARY-1"]), (m3u, ["CANARY-2", "CANARY-3"])] {
            let fields = try r.fields()
            let plain = String(decoding: fields.plainBytes, as: UTF8.self)
            let encrypted = String(decoding: fields.encryptedPayload, as: UTF8.self)
            for canary in canaries {
                #expect(!plain.contains(canary))
                #expect(encrypted.contains(canary))
            }
            #expect(fields.sourceID == r.sourceID.rawValue.uuidString)  // the one queryable field
        }
    }

    @Test func supplementsAreOmittedForAnOriginOnlyServerAndAPlainUsername() {
        let source = F.xtream(server: "https://example.com:8080", username: "alice")
        let payload = SecretPayload.make(secrets: Self.xtreamSecrets, source: source)
        #expect(payload?.serverURL == nil)
        #expect(payload?.username == nil)
    }

    @Test func aSubpathedServerCarriesTheFullURL() {
        for server in [
            "https://example.com:8080/panel", "https://example.com/panel/x?y=1", "https://example.com:8080/#frag",
        ] {
            let payload = SecretPayload.make(secrets: Self.xtreamSecrets, source: F.xtream(server: server))
            #expect(payload?.serverURL == URL(string: server))
        }
    }

    @Test func anEmailUsernameTravelsAsASupplementButAPlainOneDoesNot() {
        let email = SecretPayload.make(secrets: Self.xtreamSecrets, source: F.xtream(username: "a.b@example.com"))
        #expect(email?.username == "a.b@example.com")
        #expect(SecretPayload.make(secrets: Self.xtreamSecrets, source: F.xtream(username: nil))?.username == nil)
        #expect(SecretPayload.make(secrets: Self.xtreamSecrets, source: F.xtream(username: ""))?.username == nil)
    }

    @Test func supplementsAreInsideTheEncryptedBytesOnly() throws {
        let source = F.xtream(server: "https://example.com/CANARYPATH", username: "canary.user@example.com")
        let record = F.live(source, secrets: Self.xtreamSecrets, config: F.stamps(source, at: F.st(1)), stamp: F.st(2))
        let fields = try record.fields()
        let plain = String(decoding: fields.plainBytes, as: UTF8.self)
        let encrypted = String(decoding: fields.encryptedPayload, as: UTF8.self)
        #expect(!plain.contains("CANARYPATH") && !plain.contains("canary.user"))
        #expect(encrypted.contains("CANARYPATH") && encrypted.contains("canary.user"))
    }

    @Test func fillingOnlyFillsWhatTheLocalSourceIsMissing() {
        let full = F.xtream(server: "https://example.com:8080/panel", username: "a@example.com")
        let payload = SecretPayload.make(secrets: Self.xtreamSecrets, source: full)!
        // Receiver holds what KVS carried: the origin and no username.
        let received = F.xtream(id: full.id, server: "https://example.com:8080", username: nil)
        let filled = payload.filling(received)
        #expect(filled.xtreamServer == URL(string: "https://example.com:8080/panel"))
        #expect(filled.xtreamUsername == "a@example.com")
        // Richer or different local values are never overwritten.
        let richer = F.xtream(id: full.id, server: "https://example.com:8080/other", username: "bob")
        #expect(payload.filling(richer) == richer)
        let elsewhere = F.xtream(id: full.id, server: "https://elsewhere.example.com", username: nil)
        #expect(payload.filling(elsewhere).xtreamServer == elsewhere.xtreamServer)
    }

    @Test func tombstonesRoundTripWithNoPayload() throws {
        let id = SourceID.new()
        let tomb = SecretRecord.tombstone(sourceID: id, stamp: F.st(5))
        let fields = try tomb.fields()
        #expect(fields.deleted == 1)
        let back = try SecretRecord(fields: fields)
        #expect(back == tomb && back.isDeleted && back.payload == nil)
    }

    @Test func corruptFieldsAreRejectedNotCrashed() throws {
        let source = F.xtream()
        let good = try F.live(source, secrets: Self.xtreamSecrets, config: F.stamps(source, at: F.st(1)), stamp: F.st(2)).fields()
        var bad = good
        bad.sourceID = "not-a-uuid"
        #expect(throws: (any Error).self) { _ = try SecretRecord(fields: bad) }
        bad = good
        bad.stamp = Data("{}".utf8)
        #expect(throws: (any Error).self) { _ = try SecretRecord(fields: bad) }
        bad = good
        bad.encryptedPayload = Data("nope".utf8)
        #expect(throws: (any Error).self) { _ = try SecretRecord(fields: bad) }
    }
}

@Suite struct SecretsTransportTests {
    typealias F = SecretFixtures

    private func record(
        _ source: Source, stamp: SyncStamp, password: String = "pw"
    ) -> SecretRecord {
        F.live(source, secrets: SourceSecrets(xtreamPassword: password), config: F.stamps(source, at: F.st(1)), stamp: stamp)
    }

    @Test func aWriteOnThePhoneIsReadOnTheTVAfterDelivery() async throws {
        let cloud = InMemorySecretsCloud()
        let phone = InMemorySecretsTransport(cloud: cloud)
        let tv = InMemorySecretsTransport(cloud: cloud)
        try await tv.subscribe()
        let source = F.xtream()
        let r = record(source, stamp: F.st(10))
        #expect(try await phone.save(r) == .saved)
        #expect(tv.deliveredSignals == 1)
        var iterator = tv.remoteChanges.makeAsyncIterator()
        _ = await iterator.next()
        #expect(try await tv.fetch(source.id) == r)
        #expect(try await tv.fetchAll() == [r])
        #expect(phone.deliveredSignals == 0)  // the writer is not told about its own write
    }

    @Test func aTombstonePropagatesAsARecord() async throws {
        let cloud = InMemorySecretsCloud()
        let phone = InMemorySecretsTransport(cloud: cloud)
        let tv = InMemorySecretsTransport(cloud: cloud)
        let source = F.xtream()
        _ = try await phone.save(record(source, stamp: F.st(10)))
        let tomb = SecretRecord.tombstone(sourceID: source.id, stamp: F.st(11))
        #expect(try await phone.save(tomb) == .saved)
        let seen = try await tv.fetch(source.id)
        #expect(seen == tomb)
        #expect(seen?.isDeleted == true)
    }

    @Test func aStaleWriteNeverOverwritesANewerRecord() async throws {
        let cloud = InMemorySecretsCloud()
        let phone = InMemorySecretsTransport(cloud: cloud)
        let tv = InMemorySecretsTransport(cloud: cloud)
        let source = F.xtream()
        let newer = record(source, stamp: F.st(20, 0, F.tv), password: "new")
        let older = record(source, stamp: F.st(10), password: "old")
        _ = try await tv.save(newer)
        #expect(try await phone.save(older) == .stale(current: newer))
        #expect(try await phone.fetch(source.id) == newer)
        // Equal stamp is the same write again, not a conflict.
        #expect(try await tv.save(newer) == .saved)
    }

    @Test func aStaleTombstoneCannotDeleteANewerRecord() async throws {
        let cloud = InMemorySecretsCloud()
        let phone = InMemorySecretsTransport(cloud: cloud)
        let source = F.xtream()
        let live = record(source, stamp: F.st(20))
        _ = try await phone.save(live)
        let outcome = try await phone.save(.tombstone(sourceID: source.id, stamp: F.st(10)))
        #expect(outcome == .stale(current: live))
        #expect(try await phone.fetch(source.id) == live)
    }

    @Test func theFakeStoresTheWireFormSoPlainFieldsNeverHoldSecrets() async throws {
        let cloud = InMemorySecretsCloud()
        let phone = InMemorySecretsTransport(cloud: cloud)
        let source = F.xtream()
        _ = try await phone.save(record(source, stamp: F.st(10), password: "pw-CANARY-9"))
        let wire = cloud.wireRecords()
        #expect(wire.count == 1)
        #expect(!String(decoding: wire[0].plainBytes, as: UTF8.self).contains("CANARY-9"))
        #expect(String(decoding: wire[0].encryptedPayload, as: UTF8.self).contains("CANARY-9"))
    }

    @Test func noAccountAndOfflineSurfaceAsUnavailableNeverACrash() async {
        let transport = InMemorySecretsTransport(cloud: InMemorySecretsCloud())
        let r = record(F.xtream(), stamp: F.st(1))
        transport.setCondition(.noAccount)
        await #expect(throws: SecretsTransportError.unavailable(.noAccount)) { _ = try await transport.save(r) }
        await #expect(throws: SecretsTransportError.unavailable(.noAccount)) { _ = try await transport.fetchAll() }
        transport.setCondition(.offline)
        await #expect(throws: SecretsTransportError.unavailable(.network)) { _ = try await transport.save(r) }
        await #expect(throws: SecretsTransportError.unavailable(.network)) { try await transport.subscribe() }
    }

    @Test func aFullQuotaBlocksWritesButNotReads() async throws {
        let cloud = InMemorySecretsCloud()
        let transport = InMemorySecretsTransport(cloud: cloud)
        let source = F.xtream()
        _ = try await transport.save(record(source, stamp: F.st(1)))
        transport.setCondition(.quotaExceeded)
        await #expect(throws: SecretsTransportError.unavailable(.quotaExceeded)) {
            _ = try await transport.save(record(source, stamp: F.st(2)))
        }
        #expect(try await transport.fetch(source.id)?.stamp == F.st(1))
    }

    // MARK: outbox

    @Test func theOfflineQueueFlushesOnReconnect() async throws {
        let cloud = InMemorySecretsCloud()
        let phone = InMemorySecretsTransport(cloud: cloud)
        let outbox = SecretsOutbox(transport: phone)
        let source = F.xtream()
        phone.setCondition(.offline)
        await outbox.enqueue(record(source, stamp: F.st(10)))
        let offline = await outbox.flush()
        #expect(offline.unavailable && offline.flushed == 0)
        #expect(await outbox.pendingCount == 1)
        #expect(cloud.wireRecords().isEmpty)

        phone.setCondition(.available)
        let online = await outbox.flush()
        #expect(online.flushed == 1 && !online.unavailable)
        #expect(await outbox.pendingCount == 0)
        #expect(cloud.wireRecords().count == 1)
    }

    @Test func theOutboxKeepsOnlyTheNewestRecordPerSource() async throws {
        let cloud = InMemorySecretsCloud()
        let phone = InMemorySecretsTransport(cloud: cloud)
        let outbox = SecretsOutbox(transport: phone)
        let source = F.xtream()
        await outbox.enqueue(record(source, stamp: F.st(10), password: "one"))
        await outbox.enqueue(record(source, stamp: F.st(30), password: "three"))
        await outbox.enqueue(record(source, stamp: F.st(20), password: "two"))  // older: ignored
        #expect(await outbox.pendingCount == 1)
        _ = await outbox.flush()
        #expect(try await phone.fetch(source.id)?.payload?.secrets.xtreamPassword == "three")
        #expect(phone.saveCount == 1)
    }

    @Test func aQuotaFailureKeepsTheQueueAndASupersededRecordIsReported() async throws {
        let cloud = InMemorySecretsCloud()
        let phone = InMemorySecretsTransport(cloud: cloud)
        let tv = InMemorySecretsTransport(cloud: cloud)
        let outbox = SecretsOutbox(transport: phone)
        let source = F.xtream()
        phone.setCondition(.quotaExceeded)
        await outbox.enqueue(record(source, stamp: F.st(10)))
        #expect(await outbox.flush().unavailable)
        #expect(await outbox.pendingCount == 1)

        phone.setCondition(.available)
        let newer = record(source, stamp: F.st(50, 0, F.tv), password: "tv-wins")
        _ = try await tv.save(newer)
        let result = await outbox.flush()
        #expect(result.superseded == [newer])
        #expect(await outbox.pendingCount == 1)  // not dequeued until the winner is applied
        await outbox.discard(sourceID: source.id, supersededBy: newer.stamp)
        #expect(await outbox.pendingCount == 0)
        #expect(try await phone.fetch(source.id) == newer)
    }

    @Test func subscribingIsCountedAndRepeatable() async throws {
        let transport = InMemorySecretsTransport(cloud: InMemorySecretsCloud())
        try await transport.subscribe()
        try await transport.subscribe()
        #expect(transport.subscribeCount == 2)
    }
}
