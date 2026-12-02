import Foundation
import SpotterModels
import Storage
import Testing

@testable import CloudSync

/// Fix round 2: the supplement rule is uniform (supplement what the KVS record lacks), and nil-server sources
/// keep their KVS record but publish no CloudKit payload and no tombstone.
@Suite struct SecretUniformSupplementTests {
    typealias F = SecretFixtures

    private func service(_ transport: InMemorySecretsTransport, local: any SecretStore = InMemorySecretStore()) -> SecretSyncService {
        SecretSyncService(local: local, transport: transport, isSyncEnabled: { true }, nextStamp: { F.st(5_000) })
    }

    @Test(arguments: ["https://userhost.test", "a@mailbox.test"])
    func aUsernameKVSDropsTravelsOnlyInTheEncryptedPayloadAndAppliesOnBindingMatch(username: String) async throws {
        let id = SourceID.new()
        let full = F.xtream(id: id, username: username)
        let kvs = SourceSyncProjection.record(from: full, stamp: F.st(10))
        // Absent from every KVS byte.
        let kvsBytes = String(decoding: try SyncCoding.encode(kvs), as: UTF8.self)
        #expect(kvs.xtreamUsername.value == nil && !kvsBytes.contains(".test"))
        // Present in the encrypted payload, absent from plain fields.
        let record = F.live(full, secrets: SourceSecrets(xtreamPassword: "pw"), config: ConfigStamps(kvs), stamp: F.st(100))
        let fields = try record.fields()
        #expect(String(decoding: fields.encryptedPayload, as: UTF8.self).contains(".test"))
        #expect(!String(decoding: fields.plainBytes, as: UTF8.self).contains(".test"))
        // Applied on a binding match to a receiver whose KVS-built source has no username.
        let svc = service(InMemorySecretsTransport(cloud: InMemorySecretsCloud()))
        await svc.setConfig(ConfigStamps(kvs), for: id)
        let received = Box(F.xtream(id: id, username: nil))
        let out = try await svc.receive([record], kvs: [id: kvs]) { _, payload, mode in
            received.set(mode == .adopt ? payload.adopting(received.get(), kvs: kvs) : payload.filling(received.get()))
        }
        guard case .applied = out[id] else { Issue.record("not applied: \(String(describing: out[id]))"); return }
        #expect(received.get().xtreamUsername == username)
    }

    @Test func aUsernameKVSCarriesIsNotDuplicated() {
        for username in ["alice", "user.name", ""] {
            #expect(SecretPayload.make(secrets: SourceSecrets(), source: F.xtream(username: username))?.username == nil)
        }
        #expect(SecretPayload.make(secrets: SourceSecrets(), source: F.xtream(username: nil))?.username == nil)
    }

    @Test func aNilServerSourceKeepsItsKVSRecordButHasNoPayloadAndNoTombstone() async throws {
        let noServer = Source(id: .new(), name: "X", kind: .xtream, xtreamServer: nil, xtreamUsername: "u", addedAt: Date())
        let kvs = SourceSyncProjection.record(from: noServer, stamp: F.st(1))
        #expect(kvs.id == noServer.id && kvs.xtreamServer.value == nil)  // metadata still syncs
        let transport = InMemorySecretsTransport(cloud: InMemorySecretsCloud())
        let local = InMemorySecretStore()
        try await local.setSourceSecrets(SourceSecrets(xtreamPassword: "typed-here"), for: noServer.id)
        let svc = service(transport, local: local)

        #expect(await svc.publish(secrets: SourceSecrets(xtreamPassword: "typed-here"), source: noServer, configStamps: ConfigStamps(kvs)) == .skippedLocalOnly)
        #expect(try await svc.remove(sourceID: noServer.id, source: noServer) == .deletedLocalOnly)
        #expect(try await local.sourceSecrets(noServer.id) == nil)  // local delete still happens
        #expect(transport.saveCount == 0)  // no tombstone without prior synced state (one read-only lookup is fine)
        #expect(await svc.pendingUploads == 0)
    }

    @Test func aLocalOnlySourceWithSyncedStateStillTombstonesOnExplicitDelete() async throws {
        let noServer = Source(id: .new(), name: "X", kind: .xtream, xtreamServer: nil, addedAt: Date())
        // (1) a CloudKit record exists for it; (2) a known pair exists (it once had a projectable endpoint).
        let cloud = InMemorySecretsCloud()
        let other = InMemorySecretsTransport(cloud: cloud)
        let source = F.xtream(id: noServer.id)
        _ = try await other.save(F.live(source, secrets: SourceSecrets(xtreamPassword: "x"), config: F.stamps(source, at: F.st(1)), stamp: F.st(2)))
        let transport = InMemorySecretsTransport(cloud: cloud)
        let svc = service(transport)
        #expect(try await svc.remove(sourceID: noServer.id, source: noServer) == .deletedAndTombstoned)
        #expect(try await other.fetch(noServer.id)?.isDeleted == true)

        let second = Source(id: .new(), name: "Y", kind: .xtream, xtreamServer: nil, addedAt: Date())
        let t2 = InMemorySecretsTransport(cloud: InMemorySecretsCloud())
        let svc2 = service(t2)
        await svc2.setConfig(F.stamps(second, at: F.st(1)), for: second.id)
        #expect(try await svc2.remove(sourceID: second.id, source: second) == .deletedAndTombstoned)
    }

    @Test func aProjectableSourceStillTombstonesWhenRemovedWithItsSource() async throws {
        let source = F.xtream()
        let transport = InMemorySecretsTransport(cloud: InMemorySecretsCloud())
        let svc = service(transport)
        #expect(try await svc.remove(sourceID: source.id, source: source) == .deletedAndTombstoned)
        #expect(try await transport.fetch(source.id)?.isDeleted == true)
    }

    final class Box: @unchecked Sendable {
        private let lock = NSLock()
        private var value: Source
        init(_ value: Source) { self.value = value }
        func get() -> Source { lock.withLock { value } }
        func set(_ v: Source) { lock.withLock { value = v } }
    }
}
