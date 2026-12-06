import CloudSync
import Foundation
import SpotterModels
import Storage
import Testing
@testable import Spotter

/// Device bug: sources whose credentials PREDATE sync (added before the coordinator installed its gate) got their first
/// pair with the first join and were never bound to it, so they stayed blocked for good although the Keychain held a
/// working password. The fix binds a first pair only with EVIDENCE that the stored credentials belong to the connection
/// the pair names (the local source carries exactly that connection and the Keychain holds the secret its kind needs).
/// Merely holding a Keychain item proves nothing: a peer may have changed the server before this device ever bound.
@MainActor
struct SyncLegacyCredentialBindingTests {
    private func gates(_ device: SyncTestDevice, _ ids: [SourceID]) async -> [Bool] {
        var out: [Bool] = []
        for id in ids { out.append(await device.coordinator.service.mayRequest(sourceID: id)) }
        return out
    }

    private let second = SourceDraft(
        name: "Panel2", kind: .xtream, xtreamServer: "two.example.com:8080", xtreamUsername: "user2", xtreamPassword: "pw-two")

    private func settledTV(_ cloud: InMemoryCloud, _ secrets: InMemorySecretsCloud) async -> SyncTestDevice {
        let tv = SyncTestDevice(cloud: cloud, secretsCloud: secrets, synthesizesInitialSync: false)
        await tv.launch()
        #expect(await eventually { await tv.contactSleeper.pending == 1 })
        await tv.contactSleeper.fire()
        #expect(await eventually { tv.coordinator.engine.cloudContact == .settled })
        #expect(await eventually { SyncKeys.all.allSatisfy { tv.kvs.data(forKey: $0) != nil } })  // the cloud holds content
        return tv
    }

    /// A cloud that already holds content (so the phone JOINS through cached content) and a phone whose two Xtream
    /// sources were added with no gate installed (no pair at all). `firstGates` is the verdict sampled right after the
    /// pass that created the first pairs.
    private func legacyPhone() async throws -> (
        phone: SyncTestDevice, tv: SyncTestDevice, cloud: InMemoryCloud, secrets: InMemorySecretsCloud, ids: [SourceID],
        firstGates: [Bool]?
    ) {
        let cloud = InMemoryCloud(), secrets = InMemorySecretsCloud()
        let tv = await settledTV(cloud, secrets)
        let phone = SyncTestDevice(cloud: cloud, secretsCloud: secrets, synthesizesInitialSync: false, prefilledSilently: true)
        await phone.loadStores()
        let a = try await phone.add(phone.xtream)
        let b = try await phone.add(second)
        #expect(await phone.coordinator.service.state.configPairs.isEmpty)  // no pair predates the join
        var firstSight: [Bool]?
        phone.coordinator.beforeWriteForTesting = {  // runs inside `apply`, right AFTER `reconcilePairs`
            guard firstSight == nil, await !phone.coordinator.service.state.configPairs.isEmpty else { return }
            var sample: [Bool] = []
            for id in [a, b] { sample.append(await phone.coordinator.service.mayRequest(sourceID: id)) }
            firstSight = sample
        }
        await phone.startSync()
        phone.coordinator.beforeWriteForTesting = nil
        await phone.active()
        return (phone, tv, cloud, secrets, [a, b], firstSight)
    }

    private func relaunch(
        _ phone: SyncTestDevice, _ cloud: InMemoryCloud, _ secrets: InMemorySecretsCloud, cloudKitOffline: Bool = false
    ) async -> SyncTestDevice {
        let relaunched = SyncTestDevice(
            cloud: cloud, secretsCloud: secrets, root: phone.root, secrets: phone.secrets, flag: phone.flag,
            synthesizesInitialSync: false, prefilledSilently: true)
        if cloudKitOffline { relaunched.transport.setCondition(.offline) }  // nothing may restore credentials from CloudKit
        await relaunched.launch()
        await relaunched.active()
        return relaunched
    }

    @Test func aLibraryThatPredatesSyncStaysUsableThroughTheFirstJoinAndUploadsItsCredentials() async throws {
        let (phone, _, cloud, secrets, ids, _) = try await legacyPhone()
        #expect(await gates(phone, ids) == [true, true])  // the stored passwords belong to exactly these connections
        // The sweep can run now: both credentials reach CloudKit (they stayed at 0 uploads while blocked).
        #expect(await eventually { (try? await phone.transport.fetch(ids[0])) != nil })
        #expect(await eventually { (try? await phone.transport.fetch(ids[1])) != nil })
        // The user re-enters one password through the real edit path: the NEW password is what reaches CloudKit.
        var draft = try #require(await phone.sources.draft(for: ids[0]))
        draft.xtreamPassword = "pw-NEW"
        try await phone.sources.update(ids[0], with: draft)
        await phone.coordinator.waitForRefreshes()
        await phone.flush()
        await phone.active()
        #expect(await gates(phone, ids) == [true, true])
        #expect(await eventually { (try? await phone.transport.fetch(ids[0]))?.payload?.secrets.xtreamPassword == "pw-NEW" })
        // Durable: CloudKit is unreachable at relaunch, so only the persisted binding can supply the verdict.
        let relaunched = await relaunch(phone, cloud, secrets, cloudKitOffline: true)
        #expect(await gates(relaunched, ids) == [true, true])
        let bound = await relaunched.coordinator.service.state.binding
        #expect(ids.allSatisfy { bound.credential[$0] != nil })  // bound revisions, not "untracked"
        #expect(relaunched.coordinator.awaitingCredentials.isEmpty)
    }

    @Test func theFirstPairIsBoundInTheSamePassThatCreatesItNotAPassLater() async throws {
        let (_, _, _, _, _, firstGates) = try await legacyPhone()
        #expect(firstGates == [true, true])  // no window in which refreshes are denied and "needs login" is set
    }

    /// A peer changed the source's server before this device ever bound credentials: the Keychain item is for the OLD
    /// connection. Nothing may be sent anywhere with it, on the first pass or on any later one.
    @Test func aPeerChangedConnectionIsNeverBoundToTheOldPasswordAndNothingIsSent() async throws {
        let cloud = InMemoryCloud(), secrets = InMemorySecretsCloud()
        let phone = SyncTestDevice(cloud: cloud, secretsCloud: secrets, synthesizesInitialSync: false, prefilledSilently: true)
        await phone.loadStores()
        let id = try await phone.add(phone.xtream)  // example.com:8080 / user, password pw-secret-1
        let providerCallsBefore = await phone.loading.channelCalls + phone.loading.guideCalls
        // The cloud already names a DIFFERENT connection for the same source (a peer edited it).
        let peer = DeviceID.new()
        let moved = Source(
            id: id, name: "Panel", kind: .xtream, xtreamServer: URL(string: "http://moved.example.com:8080"),
            xtreamUsername: "peer-user", addedAt: Date(timeIntervalSince1970: 1_700_000_000))
        let stamp = SyncStamp(millis: 4_000_000_000_000, counter: 0, device: peer)
        let raw = cloud.device()
        func put<D: Codable & Sendable>(_ document: D, _ key: String) throws {
            raw.set(try SyncCoding.encode(SyncEnvelope(writer: peer, body: document)), forKey: key)
        }
        try put(SourcesSyncDocument.seeded(from: [moved], stamp: stamp), SyncKeys.sources)
        try put(PreferencesSyncDocument.seeded(from: Preferences(), stamp: stamp), SyncKeys.preferences)
        try put(OverridesSyncDocument.seeded(from: MatchOverrides(), stamp: stamp), SyncKeys.overrides)
        cloud.silentlyRefill(phone.kvs.base)
        await phone.startSync()  // the first pass: the pair names the peer's connection, the local source still has the old one
        #expect(phone.coordinator.engine.cloudContact == .cachedContent)
        #expect(await gates(phone, [id]) == [false])
        await phone.active()  // the SECOND reconciliation pass: the pair now matches the current one
        await phone.coordinator.secretsCycle()
        #expect(await gates(phone, [id]) == [false])
        // A refresh is denied before any request is built, and nothing was uploaded.
        await phone.sources.refresh(id, force: true)
        await phone.sources.waitForRefresh(id)
        #expect(phone.sources.statuses[id]?.channelsProblem == .credentialsMissing)
        let providerCallsAfter = await phone.loading.channelCalls + phone.loading.guideCalls
        #expect(providerCallsAfter == providerCallsBefore)  // ZERO provider requests
        #expect(phone.transport.saveCount == 0)  // ZERO credential uploads
        #expect(try await phone.transport.fetch(id) == nil)
        #expect(await phone.coordinator.service.pendingUploads == 0)
    }

    @Test func aKeychainItemThatIsNotTheSecretItsKindNeedsIsNotEvidence() async throws {
        let cloud = InMemoryCloud(), secrets = InMemorySecretsCloud()
        _ = await settledTV(cloud, secrets)
        let phone = SyncTestDevice(cloud: cloud, secretsCloud: secrets, synthesizesInitialSync: false, prefilledSilently: true)
        await phone.loadStores()
        let a = try await phone.add(phone.xtream)
        let b = try await phone.add(second)
        // The second source's Keychain item holds only a guide override: an item, but no Xtream password.
        try await phone.secrets.setSourceSecrets(
            SourceSecrets(guideOverrideURL: URL(string: "http://guide.example.com/epg.xml")), for: b)
        await phone.startSync()
        await phone.active()
        #expect(await gates(phone, [a, b]) == [true, false])
    }

    /// The persisted shape the owner's phone is in: pairs known, binding config set, NO credential ever bound.
    private func writeStuckState(_ phone: SyncTestDevice, ids: [SourceID]) async throws {
        phone.coordinator.stop()
        await phone.coordinator.waitForRefreshes()
        for _ in 0..<80 { await Task.yield() }  // the old process has nothing left that could rewrite the file
        var state = await phone.coordinator.service.state
        var binding = CredentialBinding()
        for id in ids {
            let pair = try #require(state.configPairs[id])
            binding.setConfig(pair.revision, for: id)
        }
        state.binding = binding
        state.appliedStamps = [:]
        state.localIntentStamps = [:]
        state.uploadedSources = []
        try SyncCoding.encode(state).write(to: phone.root.appending(path: "sync-secrets.json"), options: .atomic)
    }

    /// A source already stuck never-bound has lost the history that proved its password belongs to the pair, so it is
    /// NOT healed by presence alone: it stays gated until a matching synced record arrives or the user validates it.
    @Test func anAlreadyStuckSourceStaysGatedUntilTheUserValidatesAndTheWarningFollowsTheVerdict() async throws {
        let (phone, _, cloud, secrets, ids, _) = try await legacyPhone()
        try await writeStuckState(phone, ids: ids)
        let relaunched = await relaunch(phone, cloud, secrets, cloudKitOffline: true)  // only local state can speak
        #expect(await gates(relaunched, ids) == [false, false])
        #expect(relaunched.coordinator.awaitingCredentials == Set(ids))
        let callsBefore = await relaunched.loading.channelCalls
        // The writer: a refresh of a gated source sets the warning (and never reaches the provider).
        await relaunched.sources.refresh(ids[0], force: true)
        await relaunched.sources.waitForRefresh(ids[0])
        #expect(relaunched.sources.statuses[ids[0]]?.channelsProblem == .credentialsMissing)
        let callsAfter = await relaunched.loading.channelCalls
        #expect(callsAfter == callsBefore)
        // Explicit validation (re-entering the password through the real edit path) rebinds exactly that source...
        var draft = try #require(await relaunched.sources.draft(for: ids[0]))
        draft.xtreamPassword = "pw-re-entered"
        try await relaunched.sources.update(ids[0], with: draft)
        await relaunched.coordinator.waitForRefreshes()
        #expect(await gates(relaunched, ids) == [true, false])
        // ...and the clearer: a refresh that reaches the provider removes the warning; the sibling keeps showing it.
        await relaunched.sources.refresh(ids[0], force: true)
        await relaunched.sources.waitForRefresh(ids[0])
        #expect(relaunched.sources.statuses[ids[0]]?.channelsProblem == nil)
        await relaunched.sources.refresh(ids[1], force: true)
        await relaunched.sources.waitForRefresh(ids[1])
        #expect(relaunched.sources.statuses[ids[1]]?.channelsProblem == .credentialsMissing)
    }

    @Test func aSourceThatArrivesBySyncWithoutLocalCredentialsStaysBlockedUntilCredentialsArrive() async throws {
        let (_, _, cloud, secrets, ids, _) = try await legacyPhone()
        let arriving = SyncTestDevice(
            cloud: cloud, secretsCloud: secrets, synthesizesInitialSync: false, prefilledSilently: true)
        arriving.transport.setCondition(.offline)  // no credentials can arrive
        await arriving.launch()
        #expect(await eventually { Set(arriving.sources.sources.map(\.id)) == Set(ids) })
        #expect(await gates(arriving, ids) == [false, false])  // no credentials here: the first pair is NOT bound
        #expect(await eventually { arriving.coordinator.awaitingCredentials == Set(ids) })
    }

    /// A pair that changed AFTER binding must block until matching credentials arrive. The receiver is first proven
    /// BOUND (a credential revision exists and the password was applied), so "may request" is not just "untracked".
    @Test func aConnectionChangedAfterBindingStillBlocksUntilMatchingCredentialsArrive() async throws {
        let (phone, _, cloud, secrets, ids, _) = try await legacyPhone()
        #expect(await eventually { (try? await phone.transport.fetch(ids[0])) != nil })
        let receiver = SyncTestDevice(
            cloud: cloud, secretsCloud: secrets, synthesizesInitialSync: false, prefilledSilently: true)
        await receiver.launch()
        #expect(await eventually { await receiver.password(of: ids[0]) == "pw-secret-1" })
        #expect(await eventually { await receiver.coordinator.service.mayRequest(sourceID: ids[0]) })
        let before = await receiver.coordinator.service.state.binding
        #expect(before.credential[ids[0]] != nil)  // really bound, with a revision
        #expect(before.credential[ids[0]] == before.config[ids[0]])
        // The phone moves the server but its new credentials never reach CloudKit.
        phone.transport.setCondition(.offline)
        var draft = try #require(await phone.sources.draft(for: ids[0]))
        draft.xtreamServer = "moved.example.com:8080"
        try await phone.sources.update(ids[0], with: draft)
        await phone.coordinator.flushNow()
        cloud.deliverPending()
        #expect(await eventually { await receiver.coordinator.service.mayRequest(sourceID: ids[0]) == false })
        let after = await receiver.coordinator.service.state.binding
        #expect(after.credential[ids[0]] == before.credential[ids[0]])  // the OLD revision is still what is bound
        #expect(after.config[ids[0]] != before.config[ids[0]])  // the connection moved on
    }
}
