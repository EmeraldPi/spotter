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
        let clock = SecretFixRound1Tests.Box<Int64>(5_000)  // monotonic, like the real hybrid clock
        return SecretSyncService(
            local: local, transport: transport, isSyncEnabled: { true },
            nextStamp: { let next = clock.get() + 1; clock.set(next); return F.st(next) })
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
            return true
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
        #expect(transport.saveCount == 0)  // never uploaded: no tombstone
        #expect(await svc.pendingUploads == 0)
    }

    /// Round 5 (c): a tombstone needs PROOF of a prior CloudKit write by this device (a confirmed upload). A cloud
    /// record written by another device or a known pair is not proof; a source uploaded while projectable and
    /// later edited to no server is.
    @Test func aLocalOnlySourceTombstonesOnlyWithProofOfAPriorUpload() async throws {
        let noServer = Source(id: .new(), name: "X", kind: .xtream, xtreamServer: nil, addedAt: Date())
        let cloud = InMemorySecretsCloud()
        let other = InMemorySecretsTransport(cloud: cloud)
        let typedElsewhere = F.xtream(id: noServer.id)
        _ = try await other.save(F.live(typedElsewhere, secrets: SourceSecrets(xtreamPassword: "x"), config: F.stamps(typedElsewhere, at: F.st(1)), stamp: F.st(2)))
        let transport = InMemorySecretsTransport(cloud: cloud)
        let svc = service(transport)
        await svc.setConfig(F.stamps(typedElsewhere, at: F.st(1)), for: noServer.id)
        #expect(try await svc.remove(sourceID: noServer.id, source: noServer) == .deletedLocalOnly)
        #expect(transport.saveCount == 0)
        #expect(try await other.fetch(noServer.id)?.isDeleted == false)

        let wasProjectable = F.xtream()
        let unprojectable = Source(id: wasProjectable.id, name: "Y", kind: .xtream, xtreamServer: nil, addedAt: Date())
        let t2 = InMemorySecretsTransport(cloud: InMemorySecretsCloud())
        let svc2 = service(t2)
        let pair = F.stamps(wasProjectable, at: F.st(1))
        await svc2.setConfig(pair, for: wasProjectable.id)
        #expect(await svc2.publish(secrets: SourceSecrets(xtreamPassword: "p"), source: wasProjectable, configStamps: pair) == .uploaded)
        #expect(try await svc2.remove(sourceID: unprojectable.id, source: unprojectable) == .deletedAndTombstoned)
        #expect(try await t2.fetch(unprojectable.id)?.isDeleted == true)
    }

    @Test func aProjectableSourceTombstonesOnlyAfterItWasUploaded() async throws {
        let source = F.xtream()
        let transport = InMemorySecretsTransport(cloud: InMemorySecretsCloud())
        let svc = service(transport)
        #expect(try await svc.remove(sourceID: source.id, source: source) == .deletedLocalOnly)  // never uploaded
        #expect(transport.saveCount == 0)
        let pair = F.stamps(source, at: F.st(1))
        await svc.setConfig(pair, for: source.id)
        #expect(await svc.publish(secrets: SourceSecrets(xtreamPassword: "p"), source: source, configStamps: pair) == .uploaded)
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
