import CloudSync
import Foundation
import SpotterModels
import Storage
import Testing
@testable import Spotter

/// Device bug: sources whose credentials PREDATE sync (added before the coordinator installed its gate) got their first
/// pair with the first join, were never bound to it, and stayed blocked for good (nothing else supplies credentials, and
/// the upload sweep needs the gate open), although the Keychain held a working password.
@MainActor
struct SyncLegacyCredentialBindingTests {
    private func gates(_ device: SyncTestDevice, _ ids: [SourceID]) async -> [Bool] {
        var out: [Bool] = []
        for id in ids { out.append(await device.coordinator.service.mayRequest(sourceID: id)) }
        return out
    }

    private let second = SourceDraft(
        name: "Panel2", kind: .xtream, xtreamServer: "two.example.com:8080", xtreamUsername: "user2", xtreamPassword: "pw-two")

    /// A cloud that already holds content (so the phone JOINS through cached content), a phone whose two Xtream sources
    /// were added with no gate installed (no pair at all).
    private func legacyPhone() async throws -> (phone: SyncTestDevice, tv: SyncTestDevice, cloud: InMemoryCloud, secrets: InMemorySecretsCloud, ids: [SourceID], firstGates: [Bool]?) {
        let cloud = InMemoryCloud(), secrets = InMemorySecretsCloud()
        let tv = SyncTestDevice(cloud: cloud, secretsCloud: secrets, synthesizesInitialSync: false)
        await tv.launch()
        #expect(await eventually { await tv.contactSleeper.pending == 1 })
        await tv.contactSleeper.fire()
        #expect(await eventually { tv.coordinator.engine.cloudContact == .settled })
        #expect(await eventually { SyncKeys.all.allSatisfy { tv.kvs.data(forKey: $0) != nil } })  // the cloud holds content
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
        #expect(await gates(phone, ids) == [true, true])  // the stored passwords still belong to these sources
        // The sweep can run now: both credentials reach CloudKit (they stayed at 0 uploads while blocked).
        #expect(await eventually { (try? await phone.transport.fetch(ids[0])) != nil })
        #expect(await eventually { (try? await phone.transport.fetch(ids[1])) != nil })
        // The user re-enters one password through the real edit path: the other stays bound, nothing flaps.
        var draft = try #require(await phone.sources.draft(for: ids[0]))
        draft.xtreamPassword = "pw-NEW"
        try await phone.sources.update(ids[0], with: draft)
        await phone.coordinator.waitForRefreshes()
        await phone.flush()
        await phone.active()
        #expect(await gates(phone, ids) == [true, true])
        let relaunched = await relaunch(phone, cloud, secrets)  // durable: a force-quit does not change the verdict
        #expect(await gates(relaunched, ids) == [true, true])
        #expect(relaunched.coordinator.awaitingCredentials.isEmpty)
    }

    @Test func theFirstPairIsBoundInTheSamePassThatCreatesItNotAPassLater() async throws {
        let (_, _, _, _, _, firstGates) = try await legacyPhone()
        #expect(firstGates == [true, true])  // no window in which refreshes are denied and "needs login" is set
    }

    @Test func aSourceThatArrivesBySyncWithoutLocalCredentialsStaysBlockedUntilCredentialsArrive() async throws {
        let (phone, _, cloud, secrets, ids, _) = try await legacyPhone()
        let arriving = SyncTestDevice(
            cloud: cloud, secretsCloud: secrets, synthesizesInitialSync: false, prefilledSilently: true)
        arriving.transport.setCondition(.offline)  // no credentials can arrive
        await arriving.launch()
        #expect(await eventually { Set(arriving.sources.sources.map(\.id)) == Set(ids) })
        #expect(await gates(arriving, ids) == [false, false])  // no credentials here: the first pair is NOT bound
        #expect(await eventually { arriving.coordinator.awaitingCredentials == Set(ids) })
        _ = phone
    }

    /// The persisted shape the owner's phone is in: pairs known, binding config set, NO credential ever bound.
    private func writeStuckState(_ phone: SyncTestDevice, ids: [SourceID], invalidated: Set<SourceID> = []) async throws {
        phone.coordinator.stop()
        await phone.coordinator.waitForRefreshes()
        for _ in 0..<80 { await Task.yield() }  // the old process has nothing left that could rewrite the file
        var state = await phone.coordinator.service.state
        var binding = CredentialBinding()
        for id in ids {
            let pair = try #require(state.configPairs[id])
            binding.setConfig(pair.revision, for: id)
            if invalidated.contains(id) { binding.invalidate(id) }
        }
        state.binding = binding
        state.appliedStamps = [:]
        state.localIntentStamps = [:]
        state.uploadedSources = []
        try SyncCoding.encode(state).write(to: phone.root.appending(path: "sync-secrets.json"), options: .atomic)
    }

    @Test func aSourceAlreadyStuckNeverBoundIsHealedByTheNextPassWhileTheKeychainHoldsItsCredentials() async throws {
        let (phone, _, cloud, secrets, ids, _) = try await legacyPhone()
        try await writeStuckState(phone, ids: ids)
        // CloudKit is unreachable at launch, so only the local Keychain can supply the verdict (no restore from a record).
        let relaunched = await relaunch(phone, cloud, secrets, cloudKitOffline: true)
        #expect(await gates(relaunched, ids) == [true, true])  // no re-entry needed
        #expect(relaunched.coordinator.awaitingCredentials.isEmpty)
    }

    @Test func theHealNeverUnblocksAnInvalidatedSourceOrOneWithoutLocalCredentials() async throws {
        let (phone, _, cloud, secrets, ids, _) = try await legacyPhone()
        try await writeStuckState(phone, ids: ids, invalidated: [ids[0]])
        try await phone.secrets.setSourceSecrets(nil, for: ids[1])  // the Keychain no longer holds this one's password
        let relaunched = await relaunch(phone, cloud, secrets, cloudKitOffline: true)
        #expect(await gates(relaunched, ids) == [false, false])  // invalidated stays blocked; no credentials stays blocked
        #expect(Set(relaunched.coordinator.awaitingCredentials) == Set(ids))
    }

    @Test func aConnectionChangedAfterBindingStillBlocksUntilMatchingCredentialsArrive() async throws {
        let (phone, tv, cloud, _, ids, _) = try await legacyPhone()
        #expect(await eventually { (try? await phone.transport.fetch(ids[0])) != nil })
        // The phone changes the server but its new credentials never reach CloudKit; the TV (credentials applied) must block.
        await tv.launch()
        cloud.deliverPending()
        #expect(await eventually { await tv.coordinator.service.mayRequest(sourceID: ids[0]) })
        phone.transport.setCondition(.offline)
        var draft = try #require(await phone.sources.draft(for: ids[0]))
        draft.xtreamServer = "moved.example.com:8080"
        try await phone.sources.update(ids[0], with: draft)
        await phone.coordinator.flushNow()
        cloud.deliverPending()
        #expect(await eventually { await tv.coordinator.service.mayRequest(sourceID: ids[0]) == false })
    }

    /// The flap: the SourcesStore refresh sets `credentialsMissing` whenever the gate denies (or the Keychain has nothing)
    /// and clears it only when a refresh actually reaches the provider. A source whose verdict is closed therefore shows
    /// the warning on every refresh; once the verdict opens (here: the user re-enters the password) the next refresh
    /// clears it. Both directions, on a source the heal must NOT reopen (invalidated).
    @Test func theWarningFollowsTheGateVerdictInBothDirections() async throws {
        let (phone, _, cloud, secrets, ids, _) = try await legacyPhone()
        try await writeStuckState(phone, ids: ids, invalidated: [ids[0]])
        let relaunched = await relaunch(phone, cloud, secrets, cloudKitOffline: true)
        #expect(await gates(relaunched, ids) == [false, true])  // the invalidated one is closed, the other healed
        await relaunched.sources.refresh(ids[0], force: true)
        await relaunched.sources.waitForRefresh(ids[0])
        #expect(relaunched.sources.statuses[ids[0]]?.channelsProblem == .credentialsMissing)  // denied: the writer
        await relaunched.sources.refresh(ids[1], force: true)
        await relaunched.sources.waitForRefresh(ids[1])
        #expect(relaunched.sources.statuses[ids[1]]?.channelsProblem == nil)  // allowed: the provider was reached
        var draft = try #require(await relaunched.sources.draft(for: ids[0]))
        draft.xtreamPassword = "pw-re-entered"
        try await relaunched.sources.update(ids[0], with: draft)  // the real edit path rebinds the source
        await relaunched.coordinator.waitForRefreshes()
        #expect(await gates(relaunched, ids) == [true, true])
        await relaunched.sources.refresh(ids[0], force: true)
        await relaunched.sources.waitForRefresh(ids[0])
        #expect(relaunched.sources.statuses[ids[0]]?.channelsProblem == nil)  // reopened: the clearer
    }
}
