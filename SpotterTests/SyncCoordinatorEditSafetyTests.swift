import CloudSync
import Foundation
import IPTVKit
import SpotterModels
import Storage
import Testing
@testable import Spotter

/// Records the order in which the store calls the gate and `onLocalChange`.
@MainActor
final class OrderLog {
    var events: [String] = []
}

@MainActor
final class OrderGate: SourceCredentialGating {
    let log: OrderLog
    let library: SourceLibrary
    init(log: OrderLog, library: SourceLibrary) {
        self.log = log
        self.library = library
    }

    func mayRequest(sourceID: SourceID) async -> Bool { true }
    func connectionEdited(_ source: Source, stampInvisible: Bool) async { log.events.append("connectionEdited") }
    func commitValidated(secrets: SourceSecrets, for source: Source) async throws -> Bool {
        log.events.append("commitValidated")
        try await library.setSecrets(secrets, for: source.id)
        return true
    }
    func sourceRemoved(_ source: Source, byLocalUser: Bool) async {}
}

@MainActor
struct SyncCoordinatorEditSafetyTests {
    private func pair() async -> (phone: SyncTestDevice, tv: SyncTestDevice) {
        let cloud = InMemoryCloud()
        let secretsCloud = InMemorySecretsCloud()
        let phone = SyncTestDevice(cloud: cloud, secretsCloud: secretsCloud)
        let tv = SyncTestDevice(cloud: cloud, secretsCloud: secretsCloud)
        await phone.launch()
        await tv.launch()
        return (phone, tv)
    }

    // MARK: Critical 1: the visibility flag is honored

    @Test func aStampVisibleEditFollowsTheStampsAndOnlyAnInvisibleEditBumpsTheGeneration() async throws {
        let (phone, _) = await pair()
        let id = try await phone.add(phone.xtream)
        let source = try #require(phone.sources.sources.first)
        func generation() async -> Int? { await phone.coordinator.service.state.binding.configGeneration[id] }
        let before = try #require(await generation())

        await phone.coordinator.connectionEdited(source, stampInvisible: false)
        #expect(await generation() == before)  // visible: the binding follows the KVS stamps, no bump

        await phone.coordinator.connectionEdited(source, stampInvisible: true)
        let bumped = try #require(await generation())
        #expect(bumped > before)  // invisible: the stamps cannot show it, so the generation fences it
    }

    @Test func aRealVisibleEditKeepsTheBindingOnTheDocumentPairAndARealPathOnlyEditFencesIt() async throws {
        let (phone, _) = await pair()
        let id = try await phone.add(phone.xtream)
        var visible = try #require(await phone.sources.draft(for: id))
        visible.xtreamServer = "other.example.com:8080"
        try await phone.sources.update(id, with: visible)
        await phone.sources.waitForRefresh(id)
        await phone.coordinator.waitForRefreshes()
        let document = try #require(await phone.coordinator.currentDocument())
        let record = try #require(document.records[id])
        #expect(await phone.coordinator.service.state.configPairs[id] == ConfigStamps(record))
        #expect(await phone.coordinator.service.mayRequest(sourceID: id))
        // The upload does not depend on the flag: the edit's record reached the cloud.
        #expect(try await phone.transport.fetch(id)?.payload?.secrets.xtreamPassword == "pw-secret-1")

        let generation = await phone.coordinator.service.state.binding.configGeneration[id]
        var pathOnly = try #require(await phone.sources.draft(for: id))
        pathOnly.xtreamServer = "other.example.com:8080/panel"
        try await phone.sources.update(id, with: pathOnly)
        await phone.coordinator.waitForRefreshes()
        let after = await phone.coordinator.service.state.binding.configGeneration[id]
        #expect(try #require(after) > (generation ?? 0))
        #expect(try await phone.transport.fetch(id)?.payload?.serverURL?.path == "/panel")
    }

    // MARK: Critical 2: an edit that lands during a pass is never lost

    @Test func anEditLandingMidPassIsNeitherOverwrittenNorLostAndNothingRemoteIsReverted() async throws {
        let (phone, tv) = await pair()
        phone.toggleFavorite("REMOTE")
        await phone.flush()

        // The TV's user edits right after the engine read the local snapshot, before its outcome is applied.
        var fired = false
        tv.coordinator.afterSnapshotForTesting = {
            guard !fired else { return }
            fired = true
            tv.toggleFavorite("MIDPASS")
        }
        await phone.deliver([phone, tv])
        #expect(await eventually { tv.favorites == ["REMOTE", "MIDPASS"] })
        #expect(fired)
        await tv.flush()
        await tv.deliver([phone, tv])
        #expect(await eventually { phone.favorites == ["REMOTE", "MIDPASS"] })  // the edit reached the cloud, REMOTE was not reverted
        #expect(tv.favorites == ["REMOTE", "MIDPASS"])
    }

    // MARK: Important 1: adopt re-verifies the binding inside the store

    @Test func anAdoptWithAMismatchedPairWritesNothingAndReturnsFalse() async throws {
        let (phone, tv) = await pair()
        let id = try await phone.add(phone.xtream)
        await phone.flush()
        await phone.deliver([phone, tv])
        #expect(await eventually { await tv.password(of: id) == "pw-secret-1" })
        let local = try #require(tv.sources.sources.first)
        let record = try #require(await tv.coordinator.currentDocument()?.records[id])
        let current = ConfigStamps(record)
        let stale = ConfigStamps(
            server: SyncStamp(millis: 1, counter: 0, device: .new()), username: SyncStamp(millis: 1, counter: 0, device: .new()))
        let payload = SecretPayload(secrets: SourceSecrets(xtreamPassword: "x"), serverURL: URL(string: "http://example.com:8080/zzz"), username: "user")

        #expect(await tv.coordinator.applyConnection(id, payload: payload, mode: .adopt, expecting: stale) == false)
        #expect(tv.sources.sources.first?.xtreamServer == local.xtreamServer)

        #expect(await tv.coordinator.applyConnection(id, payload: payload, mode: .adopt, expecting: current))
        #expect(tv.sources.sources.first?.xtreamServer?.path == "/zzz")
    }

    @Test func theStoreRunsItsOwnBindingCheckInsideTheApplyAndWritesNothingWhenItFails() async throws {
        let (phone, _) = await pair()
        let id = try await phone.add(phone.xtream)
        var changed = try #require(phone.sources.sources.first)
        changed.xtreamServer = URL(string: "http://example.com:8080/other")
        let original = phone.sources.sources.first?.xtreamServer

        #expect(await phone.sources.applyConnection(of: changed, verifying: { false }) == false)
        #expect(phone.sources.sources.first?.xtreamServer == original)
        #expect(await phone.sources.applyConnection(of: changed, verifying: { true }))
        #expect(phone.sources.sources.first?.xtreamServer == changed.xtreamServer)
        _ = id
    }

    // MARK: Important 2: the real store's call order

    @Test func theRealStoreCallsConnectionEditedThenCommitValidatedThenOnLocalChange() async throws {
        let root = URL.temporaryDirectory.appending(path: "SpotterOrder-\(UUID().uuidString)", directoryHint: .isDirectory)
        let library = SourceLibrary(
            secrets: InMemorySecretStore(), sourcesFile: root.appending(path: "sources.json"),
            cacheRoot: { root.appending(path: $0.rawValue.uuidString, directoryHint: .isDirectory) })
        let store = SourcesStore(library: library, loading: StubSourceLoading())
        let log = OrderLog()
        await store.start()
        store.credentialGate = OrderGate(log: log, library: library)
        store.onLocalChange = { _, _ in log.events.append("onLocalChange") }

        let id = try await store.add(SourceDraft(name: "Home", kind: .m3u, m3uURL: "http://example.com/a.m3u?token=1"))
        await store.waitForRefresh(id)
        #expect(log.events == ["connectionEdited", "commitValidated", "onLocalChange"])

        log.events = []
        var edit = try #require(await store.draft(for: id))
        edit.m3uURL = "http://example.com/b.m3u?token=2"
        try await store.update(id, with: edit)
        await store.waitForRefresh(id)
        #expect(log.events == ["connectionEdited", "commitValidated", "onLocalChange"])
    }

    // MARK: Upload sweep (deterministic)

    @Test func aSourceBoundUnderAPlaceholderIsUploadedByTheSweepOnceTheRealRecordExists() async throws {
        let cloud = InMemoryCloud()
        let secretsCloud = InMemorySecretsCloud()
        let phone = SyncTestDevice(cloud: cloud, secretsCloud: secretsCloud, synthesizesInitialSync: false, cloudInitialSync: true)
        await phone.launch()
        let id = try await phone.add(phone.xtream)
        #expect(await phone.coordinator.service.state.configPairs[id]?.isLocalPlaceholder == true)
        #expect(try await phone.transport.fetch(id) == nil)

        // Deliver the initial sync by hand: stop the listeners so the handler runs to completion right here.
        phone.coordinator.stop()
        cloud.deliverPending()
        let changes = phone.kvs.base.takeDeliveredChanges()
        #expect(changes.contains { $0.reason == .initialSync })
        for change in changes { await phone.coordinator.handleRemote(change) }
        await phone.coordinator.waitForRefreshes()

        let record = try #require(try await phone.transport.fetch(id))
        #expect(!record.isDeleted)
        #expect(await phone.coordinator.service.mayRequest(sourceID: id))
        #expect(await phone.coordinator.service.state.configPairs[id]?.isLocalPlaceholder == false)
    }
}
