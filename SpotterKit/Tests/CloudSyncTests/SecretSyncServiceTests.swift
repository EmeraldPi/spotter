import Foundation
import Security
import SpotterModels
import Testing

@testable import CloudSync
@testable import Storage

/// The apply rules (pure) and the service that joins Keychain, transport and the binding gate.
@Suite struct SecretApplierTests {
    typealias F = SecretFixtures

    private func record(_ source: Source, config: ConfigStamps, stamp: SyncStamp) -> SecretRecord {
        F.live(source, secrets: SourceSecrets(xtreamPassword: "pw"), config: config, stamp: stamp)
    }

    @Test func aMatchingBindingApplies() {
        let source = F.xtream()
        let kvs = SourceSyncProjection.record(from: source, stamp: F.st(10))
        let r = record(source, config: ConfigStamps(kvs), stamp: F.st(20))
        #expect(SecretApplier.decide(record: r, kvs: kvs, applied: nil) == .apply)
    }

    @Test func aServerOrUsernameStampMismatchHolds() {
        let source = F.xtream()
        let kvs = SourceSyncProjection.record(from: source, stamp: F.st(10))
        let r = record(source, config: ConfigStamps(kvs), stamp: F.st(20))
        let serverEdited = kvs.adopting(
            SourceSyncProjection.record(from: source, stamp: F.st(30)), server: true)
        let usernameEdited = kvs.adopting(
            SourceSyncProjection.record(from: source, stamp: F.st(30)), username: true)
        #expect(SecretApplier.decide(record: r, kvs: serverEdited, applied: nil) == .hold(.bindingMismatch))
        #expect(SecretApplier.decide(record: r, kvs: usernameEdited, applied: nil) == .hold(.bindingMismatch))
    }

    @Test func aNameOrEnabledChangeIsNotPartOfTheBinding() {
        let source = F.xtream()
        let kvs = SourceSyncProjection.record(from: source, stamp: F.st(10))
        let r = record(source, config: ConfigStamps(kvs), stamp: F.st(20))
        let renamed = kvs.adopting(
            SourceSyncProjection.record(from: source, stamp: F.st(30)), name: true, enabled: true)
        #expect(SecretApplier.decide(record: r, kvs: renamed, applied: nil) == .apply)
    }

    @Test func aSecretAheadOfTheMetadataHolds() {
        let source = F.xtream()
        let kvs = SourceSyncProjection.record(from: source, stamp: F.st(10))
        let r = record(source, config: ConfigStamps(SourceSyncProjection.record(from: source, stamp: F.st(30))), stamp: F.st(40))
        #expect(SecretApplier.decide(record: r, kvs: kvs, applied: nil) == .hold(.bindingMismatch))
    }

    @Test func missingMetadataHolds() {
        let source = F.xtream()
        let r = record(source, config: F.stamps(source, at: F.st(10)), stamp: F.st(20))
        #expect(SecretApplier.decide(record: r, kvs: nil, applied: nil) == .hold(.metadataMissing))
    }

    @Test func aRecordNoNewerThanTheLastAppliedOrUploadedIsIgnored() {
        let source = F.xtream()
        let kvs = SourceSyncProjection.record(from: source, stamp: F.st(10))
        let r = record(source, config: ConfigStamps(kvs), stamp: F.st(20))
        // Not newer: no secrets write, supplements fill only.
        #expect(SecretApplier.decide(record: r, kvs: kvs, applied: F.st(20)) == .fillOnly)
        #expect(SecretApplier.decide(record: r, kvs: kvs, applied: F.st(25)) == .fillOnly)
        #expect(SecretApplier.decide(record: r, kvs: kvs, applied: F.st(19)) == .apply)
    }

    @Test func aTombstoneRemovesOnlyOnAPairMatchOrAnExplicitKVSTombstone() {
        let source = F.xtream()
        let kvs = SourceSyncProjection.record(from: source, stamp: F.st(10))
        let other = SourceSyncProjection.record(from: source, stamp: F.st(30))
        let match = SecretRecord.tombstone(sourceID: source.id, configStamps: ConfigStamps(kvs), stamp: F.st(40))
        let mismatch = SecretRecord.tombstone(sourceID: source.id, configStamps: ConfigStamps(other), stamp: F.st(40))
        let unpaired = SecretRecord.tombstone(sourceID: source.id, stamp: F.st(40))
        #expect(SecretApplier.decide(record: match, kvs: kvs, applied: nil) == .remove)
        #expect(SecretApplier.decide(record: mismatch, kvs: kvs, applied: nil) == .hold(.bindingMismatch))
        #expect(SecretApplier.decide(record: unpaired, kvs: kvs, applied: nil) == .hold(.bindingMismatch))
        // No KVS record is not proof of deletion: only an explicit KVS tombstone removes.
        #expect(SecretApplier.decide(record: mismatch, kvs: nil, applied: nil) == .hold(.metadataMissing))
        #expect(SecretApplier.decide(record: mismatch, kvs: nil, kvsTombstoned: true, applied: nil) == .remove)
    }

    @Test func aTombstoneRemovesWithoutMetadataButNeverBeatsANewerLocalWrite() {
        let id = SourceID.new()
        let tomb = SecretRecord.tombstone(sourceID: id, stamp: F.st(20))
        #expect(SecretApplier.decide(record: tomb, kvs: nil, kvsTombstoned: true, applied: nil) == .remove)
        #expect(SecretApplier.decide(record: tomb, kvs: nil, applied: F.st(30)) == .ignore)
    }
}

@Suite struct SecretSyncServiceTests {
    typealias F = SecretFixtures

    /// One simulated device: its own Keychain backend and local store, a transport on the shared cloud.
    final class Device: @unchecked Sendable {
        let backend = InMemoryKeychainBackend()
        let local: KeychainSecretStore
        let transport: InMemorySecretsTransport
        let service: SecretSyncService
        private let box = Counter()

        final class Counter: @unchecked Sendable {
            private let lock = NSLock()
            private var next: Int64 = 0
            private var on = true
            func tick(_ device: DeviceID) -> SyncStamp {
                lock.withLock { next += 1; return SyncStamp(millis: 1_000 + next, counter: 0, device: device) }
            }
            var enabled: Bool { get { lock.withLock { on } } set { lock.withLock { on = newValue } } }
        }

        init(cloud: InMemorySecretsCloud, device: DeviceID, policy: KeychainSyncPolicy) {
            local = KeychainSecretStore(policy: policy, backend: backend)
            transport = InMemorySecretsTransport(cloud: cloud)
            let box = box
            service = SecretSyncService(
                local: local, transport: transport,
                isSyncEnabled: { box.enabled }, nextStamp: { box.tick(device) })
        }

        var syncEnabled: Bool { get { box.enabled } set { box.enabled = newValue } }
    }

    private func devices() -> (phone: Device, tv: Device, cloud: InMemorySecretsCloud) {
        let cloud = InMemorySecretsCloud()
        return (
            Device(cloud: cloud, device: F.phone, policy: .sourcesOnly),
            Device(cloud: cloud, device: F.tv, policy: .never), cloud)
    }

    /// `receive` after the coordinator's `setConfig` (the authoritative pair), as Task 9 does.
    private func rx(
        _ device: Device, _ records: [SecretRecord], kvs: [SourceID: SourceSyncRecord], tombstones: Set<SourceID> = [],
        apply: SecretSyncService.ConnectionApplier = SecretFixtures.accept
    ) async throws -> [SourceID: SecretSyncService.ReceiveOutcome] {
        for record in records { await device.service.setConfig(kvs[record.sourceID].map(ConfigStamps.init), for: record.sourceID) }
        return try await device.service.receive(records, kvs: kvs, kvsTombstones: tombstones, applyConnection: apply)
    }

    private func kvsRecord(_ source: Source, at stamp: SyncStamp = F.st(10)) -> SourceSyncRecord {
        SourceSyncProjection.record(from: source, stamp: stamp)
    }

    // MARK: arrival

    @Test func secretsPublishedOnThePhoneLandInTheTVKeychainWithNoManualEntry() async throws {
        let (phone, tv, _) = devices()
        let source = F.xtream()
        let kvs = kvsRecord(source)
        let secrets = SourceSecrets(xtreamPassword: "hunter2")
        try await phone.local.setSourceSecrets(secrets, for: source.id)
        #expect(await phone.service.publish(secrets: secrets, source: source, configStamps: ConfigStamps(kvs)) == .uploaded)

        let records = try await tv.transport.fetchAll()
        let outcomes = try await rx(tv, records, kvs: [source.id: kvs])
        guard case .applied = outcomes[source.id] else { Issue.record("not applied: \(String(describing: outcomes))"); return }
        #expect(try await tv.local.sourceSecrets(source.id) == secrets)
        #expect(await tv.service.mayRequest(sourceID: source.id))
        // The TV store is device-only: no synchronizable item was ever created there.
        #expect(tv.backend.items.allSatisfy { !$0.synchronizable })
    }

    @Test func aSubpathedServerAndEmailUsernameArriveAsSupplements() async throws {
        let (phone, tv, _) = devices()
        let full = F.xtream(server: "https://example.com:8080/panel", username: "a@example.com")
        let kvsSource = F.xtream(id: full.id, server: "https://example.com:8080", username: nil)
        let kvs = kvsRecord(kvsSource)
        _ = await phone.service.publish(
            secrets: SourceSecrets(xtreamPassword: "pw"), source: full, configStamps: ConfigStamps(kvs))
        let outcomes = try await rx(tv, try await tv.transport.fetchAll(), kvs: [full.id: kvs])
        guard case .applied(let supplements) = outcomes[full.id] else { Issue.record("not applied"); return }
        #expect(supplements.adopting(kvsSource, kvs: kvs) == full)
        #expect(supplements.filling(kvsSource) == full)
    }

    @Test func aMismatchedBindingIsHeldAsNeedsLoginAndAppliesWhenTheMetadataCatchesUp() async throws {
        let (phone, tv, _) = devices()
        let source = F.xtream()
        let old = kvsRecord(source, at: F.st(10))
        let edited = old.adopting(kvsRecord(source, at: F.st(30)), server: true)
        _ = await phone.service.publish(
            secrets: SourceSecrets(xtreamPassword: "pw"), source: source, configStamps: ConfigStamps(old))
        let records = try await tv.transport.fetchAll()

        // Metadata moved on locally (a connection edit) before the secret arrived: hold, write nothing.
        let held = try await rx(tv, records, kvs: [source.id: edited])
        #expect(held[source.id] == .held(.bindingMismatch))
        #expect(try await tv.local.sourceSecrets(source.id) == nil)
        #expect(await !tv.service.mayRequest(sourceID: source.id))

        // The same secret still applies against the metadata it was written for.
        let applied = try await rx(tv, records, kvs: [source.id: old])
        guard case .applied = applied[source.id] else { Issue.record("not applied"); return }
        #expect(await tv.service.mayRequest(sourceID: source.id))
        // ...and a later connection edit blocks requests again.
        await tv.service.setConfig(ConfigStamps(edited), for: source.id)
        #expect(await !tv.service.mayRequest(sourceID: source.id))
    }

    @Test func theBindingGateBlocksMetadataAheadAndSecretAheadFixtures() async throws {
        let (phone, tv, _) = devices()
        let source = F.xtream()
        let r1 = kvsRecord(source, at: F.st(10))
        let r2 = r1.adopting(kvsRecord(source, at: F.st(30)), server: true, username: true)
        _ = await phone.service.publish(
            secrets: SourceSecrets(xtreamPassword: "pw"), source: source, configStamps: ConfigStamps(r1))
        _ = try await rx(tv, try await tv.transport.fetchAll(), kvs: [source.id: r1])
        #expect(await tv.service.mayRequest(sourceID: source.id))

        // Metadata ahead: the edit arrived through KVS, its credentials have not.
        await tv.service.setConfig(ConfigStamps(r2), for: source.id)
        #expect(await !tv.service.mayRequest(sourceID: source.id))

        // Secret ahead: the credentials moved to r2 first, then the metadata went back to r1 (older KVS view).
        let applied = try await rx(tv, 
            [F.live(source, secrets: SourceSecrets(xtreamPassword: "pw2"), config: ConfigStamps(r2), stamp: F.st(9_999))],
            kvs: [source.id: r2])
        guard case .applied = applied[source.id] else { Issue.record("not applied"); return }
        #expect(await tv.service.mayRequest(sourceID: source.id))
        await tv.service.setConfig(ConfigStamps(r1), for: source.id)
        #expect(await !tv.service.mayRequest(sourceID: source.id))
    }

    @Test func aRemoteTombstoneRemovesTheLocalSecretAndForgetsTheBinding() async throws {
        let (phone, tv, _) = devices()
        let source = F.xtream()
        let kvs = kvsRecord(source)
        let secrets = SourceSecrets(xtreamPassword: "pw")
        try await phone.local.setSourceSecrets(secrets, for: source.id)
        _ = await phone.service.publish(secrets: secrets, source: source, configStamps: ConfigStamps(kvs))
        _ = try await rx(tv, try await tv.transport.fetchAll(), kvs: [source.id: kvs])
        #expect(try await tv.local.sourceSecrets(source.id) == secrets)

        _ = try await phone.service.remove(sourceID: source.id)
        let outcomes = try await rx(tv, try await tv.transport.fetchAll(), kvs: [:], tombstones: [source.id])
        #expect(outcomes[source.id] == .removed)
        #expect(try await tv.local.sourceSecrets(source.id) == nil)
    }

    @Test func receivingWithSyncOffWritesNothing() async throws {
        let (phone, tv, _) = devices()
        let source = F.xtream()
        let kvs = kvsRecord(source)
        _ = await phone.service.publish(
            secrets: SourceSecrets(xtreamPassword: "pw"), source: source, configStamps: ConfigStamps(kvs))
        tv.syncEnabled = false
        tv.backend.resetCalls()
        let outcomes = try await rx(tv, try await tv.transport.fetchAll(), kvs: [source.id: kvs])
        #expect(outcomes[source.id] == .syncOff)
        #expect(tv.backend.calls.isEmpty && tv.backend.items.isEmpty)
    }

    // MARK: delete semantics (D3)

    @Test func nilWriteWithSyncOnDeletesBothKeychainVariantsAndTombstonesTheCloudRecord() async throws {
        let (phone, _, cloud) = devices()
        let source = F.xtream()
        let secrets = SourceSecrets(xtreamPassword: "pw")
        try await phone.local.setSourceSecrets(secrets, for: source.id)
        phone.backend.seed(account: "source.\(source.id.rawValue.uuidString)", data: Data([1]), synchronizable: false)
        _ = await phone.service.publish(secrets: secrets, source: source, configStamps: F.stamps(source, at: F.st(10)))

        let outcome = try await phone.service.remove(sourceID: source.id)
        #expect(outcome == .deletedAndTombstoned)
        #expect(phone.backend.items.filter { $0.account.hasPrefix("source.") }.isEmpty)
        let wire = cloud.wireRecords()
        #expect(wire.count == 1 && wire[0].deleted == 1)
        #expect(try await phone.transport.fetch(source.id)?.isDeleted == true)
        #expect(await phone.service.pendingUploads == 0)
    }

    @Test func nilWriteWithSyncOffDeletesTheDeviceOnlyVariantOnlyAndTouchesNeitherICloudKeychainNorCloudKit() async throws {
        let cloud = InMemorySecretsCloud()
        let device = Device(cloud: cloud, device: F.phone, policy: .never)  // sync off: policy follows the switch
        device.syncEnabled = false
        let source = F.xtream()
        let account = "source.\(source.id.rawValue.uuidString)"
        device.backend.seed(account: account, data: Data([1]), synchronizable: false)
        device.backend.seed(account: account, data: Data([2]), synchronizable: true)  // iCloud Keychain copy
        device.backend.resetCalls()

        let outcome = try await device.service.remove(sourceID: source.id)
        #expect(outcome == .deletedLocalOnly)
        #expect(device.backend.items.map(\.synchronizable) == [true])  // synchronizable copy untouched
        let deletes = device.backend.calls.filter { $0.operation == .delete }
        #expect(!deletes.isEmpty && deletes.allSatisfy { $0.match == .deviceOnly })
        #expect(device.transport.totalCalls == 0)  // zero transport calls, no queued delete
        #expect(await device.service.pendingUploads == 0)
        #expect(cloud.wireRecords().isEmpty)
    }

    @Test func publishWithSyncOffUploadsAndQueuesNothing() async throws {
        let cloud = InMemorySecretsCloud()
        let device = Device(cloud: cloud, device: F.phone, policy: .never)
        device.syncEnabled = false
        let source = F.xtream()
        let outcome = await device.service.publish(
            secrets: SourceSecrets(xtreamPassword: "pw"), source: source, configStamps: F.stamps(source, at: F.st(1)))
        #expect(outcome == .skippedSyncOff)
        #expect(device.transport.totalCalls == 0)
        #expect(await device.service.pendingUploads == 0)
    }

    // MARK: queueing, ordering, scope

    @Test func anOfflinePublishQueuesAndFlushesOnReconnect() async throws {
        let (phone, tv, cloud) = devices()
        let source = F.xtream()
        phone.transport.setCondition(.offline)
        let outcome = await phone.service.publish(
            secrets: SourceSecrets(xtreamPassword: "pw"), source: source, configStamps: F.stamps(source, at: F.st(1)))
        #expect(outcome == .queued)
        #expect(await phone.service.pendingUploads == 1)
        #expect(cloud.wireRecords().isEmpty)

        phone.transport.setCondition(.available)
        let flushed = await phone.service.flush()
        #expect(flushed.flushed == 1)
        #expect(try await tv.transport.fetchAll().count == 1)
        #expect(await phone.service.pendingUploads == 0)
    }

    @Test func aNewerLocalPublishIsNotUndoneByAnOlderRemoteTombstone() async throws {
        let (phone, _, _) = devices()
        let source = F.xtream()
        let kvs = kvsRecord(source)
        _ = await phone.service.publish(
            secrets: SourceSecrets(xtreamPassword: "pw"), source: source, configStamps: ConfigStamps(kvs))
        let outcomes = try await rx(phone, 
            [.tombstone(sourceID: source.id, stamp: F.st(1))], kvs: [source.id: kvs])
        #expect(outcomes[source.id] == .ignored)
    }

    @Test func theCacheKeyIsNeverUploadedOrTouched() async throws {
        let (phone, _, cloud) = devices()
        let key = Data(repeating: 9, count: 32)
        phone.backend.seed(account: "cache-key", data: key, synchronizable: false)
        let source = F.xtream()
        let kvs = kvsRecord(source)
        let secrets = SourceSecrets(xtreamPassword: "pw")
        try await phone.local.setSourceSecrets(secrets, for: source.id)
        _ = await phone.service.publish(secrets: secrets, source: source, configStamps: ConfigStamps(kvs))
        _ = try await phone.service.remove(sourceID: source.id)
        _ = try await phone.local.migrateToSynchronizable()

        let cache = phone.backend.items.filter { $0.account == "cache-key" }
        #expect(cache.count == 1 && !cache[0].synchronizable && cache[0].data == key)
        for wire in cloud.wireRecords() {
            #expect(wire.sourceID != "cache-key")
            #expect(!String(decoding: wire.encryptedPayload, as: UTF8.self).contains(key.base64EncodedString()))
        }
    }

    @Test func serviceStateRoundTripsSoTheBindingSurvivesARestart() async throws {
        let (phone, _, _) = devices()
        let source = F.xtream()
        let kvs = kvsRecord(source)
        await phone.service.setConfig(ConfigStamps(kvs), for: source.id)
        _ = await phone.service.publish(
            secrets: SourceSecrets(xtreamPassword: "pw"), source: source, configStamps: ConfigStamps(kvs))
        #expect(await phone.service.markValidated(ConfigStamps(kvs), for: source.id))
        let state = await phone.service.state
        let decoded = try JSONDecoder().decode(SecretSyncState.self, from: JSONEncoder().encode(state))
        #expect(decoded == state)
        #expect(decoded.binding.mayRequest(sourceID: source.id))
        #expect(decoded.appliedStamps[source.id] != nil)
    }
}
