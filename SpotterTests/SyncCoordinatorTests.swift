import CloudSync
import Foundation
import SpotterModels
import Storage
import Testing
@testable import Spotter

@MainActor
struct SyncCoordinatorTests {
    private func pair() async -> (phone: SyncTestDevice, tv: SyncTestDevice) {
        let cloud = InMemoryCloud()
        let secretsCloud = InMemorySecretsCloud()
        let phone = SyncTestDevice(cloud: cloud, secretsCloud: secretsCloud)
        let tv = SyncTestDevice(cloud: cloud, secretsCloud: secretsCloud)
        await phone.launch()
        await tv.launch()
        return (phone, tv)
    }

    // MARK: Convergence

    @Test func aFavoriteConverges() async {
        let (phone, tv) = await pair()
        phone.toggleFavorite("LAL")
        await phone.flush()
        await phone.deliver([phone, tv])
        #expect(await eventually { tv.favorites == ["LAL"] })
        #expect(phone.coordinator.isEnabled && tv.coordinator.isEnabled)
    }

    @Test func aSourceAddedOnOneDeviceAppearsOnTheOtherAndADeleteConverges() async throws {
        let (phone, tv) = await pair()
        let id = try await phone.add(phone.m3u)
        await phone.flush()
        await phone.deliver([phone, tv])
        #expect(await eventually { tv.sources.sources.map(\.id) == [id] })

        await phone.sources.delete(id)
        await phone.flush()
        await phone.deliver([phone, tv])
        #expect(await eventually { tv.sources.sources.isEmpty })
        #expect(await tv.password(of: id) == nil)
        #expect((try? await tv.library.secrets(for: id)) == nil)
    }

    @Test func aRenameOnBothSidesProducesOneQuietConflictRowAndBothConverge() async throws {
        let (phone, tv) = await pair()
        let id = try await phone.add(phone.m3u)
        await phone.flush()
        await phone.deliver([phone, tv])
        #expect(await eventually { tv.sources.sources.map(\.id) == [id] })

        // The TV edits while sync is off (it stamps locally, publishes nothing), the phone renames and publishes.
        await tv.coordinator.setEnabled(false)
        var tvDraft = try #require(await tv.sources.draft(for: id))
        tvDraft.name = "TV Name"
        try await tv.sources.update(id, with: tvDraft)
        await tv.flush()
        var phoneDraft = try #require(await phone.sources.draft(for: id))
        phoneDraft.name = "Phone Name"
        try await phone.sources.update(id, with: phoneDraft)
        await phone.flush()
        await phone.deliver([phone, tv])
        await tv.coordinator.setEnabled(true)
        await tv.deliver([phone, tv])
        #expect(await eventually { tv.coordinator.conflicts.count == 1 })
        let row = try #require(tv.coordinator.conflicts.first)
        #expect(row.sourceID == id && row.field == .name)
        await phone.deliver([phone, tv])
        #expect(await eventually { phone.sources.sources.first?.name == tv.sources.sources.first?.name })
        // Quiet: a row, never an alert, and nothing else was applied twice.
        #expect(tv.sources.sources.count == 1)
    }

    @Test func aSyncOffDeviceIsSilentThenUnionsOnReEnable() async {
        let (phone, tv) = await pair()
        await tv.coordinator.setEnabled(false)
        #expect(!tv.coordinator.isEnabled)
        #expect(tv.coordinator.availability == .disabled)
        let writesBefore = tv.kvs.totalWrites
        tv.toggleFavorite("TVFAV")
        await tv.flush()
        #expect(tv.kvs.totalWrites == writesBefore)  // nothing reaches the key-value store while off

        phone.toggleFavorite("PHONEFAV")
        await phone.flush()
        await phone.deliver([phone, tv])
        for _ in 0..<40 { await Task.yield() }
        #expect(tv.favorites == ["TVFAV"])  // and nothing is read while off

        await tv.coordinator.setEnabled(true)
        await tv.deliver([phone, tv])
        #expect(await eventually { tv.favorites == ["TVFAV", "PHONEFAV"] })
        await phone.deliver([phone, tv])
        #expect(await eventually { phone.favorites == ["TVFAV", "PHONEFAV"] })
    }

    @Test func consentFlipsTheKeychainPolicyTogetherWithTheService() async {
        let (phone, _) = await pair()
        #expect(await phone.policy.calls.last == .sourcesOnly)
        await phone.coordinator.setEnabled(false)
        #expect(await phone.policy.calls.last == .never)
        await phone.coordinator.setEnabled(true)
        #expect(await phone.policy.calls.last == .sourcesOnly)
        #expect(await phone.flag.value == true)
    }

    // MARK: Debounce

    @Test func fiveEditsCoalesceIntoOneKeyValueWriteAfterTheDebounce() async {
        let (phone, _) = await pair()
        let before = phone.kvs.writes(for: SyncKeys.preferences)
        for index in 1...5 { phone.toggleFavorite("T\(index)") }
        for _ in 0..<20 { await Task.yield() }
        // One timer pending (each edit replaced the previous one) and nothing written yet.
        #expect(await phone.sleeper.pending == 1)
        #expect(phone.kvs.writes(for: SyncKeys.preferences) == before)
        await phone.sleeper.fire()
        #expect(await eventually { phone.kvs.writes(for: SyncKeys.preferences) == before + 1 })
        for _ in 0..<40 { await Task.yield() }
        #expect(phone.kvs.writes(for: SyncKeys.preferences) == before + 1)
    }

    @Test func aBackgroundFlushDoesNotWaitForTheTimer() async {
        let (phone, tv) = await pair()
        let before = phone.kvs.writes(for: SyncKeys.preferences)
        phone.toggleFavorite("NOW")
        await phone.flush()  // `.background`, no timer fired
        #expect(phone.kvs.writes(for: SyncKeys.preferences) == before + 1)
        await phone.deliver([phone, tv])
        #expect(await eventually { tv.favorites == ["NOW"] })
    }

    // MARK: Secrets

    @Test func secretsWrittenOnThePhoneLandInTheTVKeychainWithNoManualEntry() async throws {
        let (phone, tv) = await pair()
        let id = try await phone.add(phone.xtream)
        await phone.flush()
        await phone.deliver([phone, tv])
        #expect(await eventually { await tv.password(of: id) == "pw-secret-1" })
        #expect(await eventually { await tv.loading.channelCalls >= 1 })  // the forced first load
        let local = try #require(tv.sources.sources.first)
        #expect(local.xtreamUsername == "user")
        #expect(await tv.coordinator.service.mayRequest(sourceID: id))
        #expect(tv.coordinator.awaitingCredentials.isEmpty)
        // Nothing secret travelled through the key-value store.
        for text in [phone.wireText, phone.syncFilesText, tv.syncFilesText] {
            #expect(!text.contains("pw-secret-1"))
            #expect(!text.contains("tok-secret"))
        }
    }

    @Test func aPathOnlyEditReachesTheTVThroughTheCloudKitRecord() async throws {
        let (phone, tv) = await pair()
        let id = try await phone.add(phone.xtream)
        await phone.flush()
        await phone.deliver([phone, tv])
        #expect(await eventually { await tv.password(of: id) == "pw-secret-1" })

        var edit = try #require(await phone.sources.draft(for: id))
        edit.xtreamServer = "example.com:8080/panel"
        try await phone.sources.update(id, with: edit)
        await phone.sources.waitForRefresh(id)
        await phone.coordinator.waitForRefreshes()
        await phone.flush()
        await phone.deliver([phone, tv])
        await tv.active()
        #expect(await eventually { tv.sources.sources.first?.xtreamServer?.path == "/panel" })
    }

    @Test func credentialsThatHaveNotArrivedNeverIssueARequestAndNeverBecomeAnErrorState() async throws {
        let (phone, tv) = await pair()
        await tv.transport.setCondition(.offline)
        let id = try await phone.add(phone.xtream)
        await phone.flush()
        await phone.deliver([phone, tv])
        #expect(await eventually { tv.sources.sources.map(\.id) == [id] })
        #expect(await eventually { tv.coordinator.awaitingCredentials == [id] })
        #expect(await tv.loading.channelCalls == 0)
        #expect(tv.sources.statuses[id]?.channelsProblem == nil)
        #expect(!(await tv.coordinator.mayRequest(sourceID: id)))
        if case .problem = tv.coordinator.availability { Issue.record("a waiting source must not be a sync problem") }

        // Still offline on `.active`: still waiting, still quiet.
        await tv.active()
        #expect(tv.coordinator.awaitingCredentials == [id])
        #expect(await tv.loading.channelCalls == 0)

        // The transport comes back; the next remote change retries.
        await tv.transport.setCondition(.available)
        phone.toggleFavorite("PING")
        await phone.flush()
        await phone.deliver([phone, tv])
        #expect(await eventually { await tv.password(of: id) == "pw-secret-1" })
        #expect(await eventually { await tv.loading.channelCalls >= 1 })
        #expect(await eventually { tv.coordinator.awaitingCredentials.isEmpty })
    }

    @Test func credentialsAreAlsoRetriedOnActive() async throws {
        let (phone, tv) = await pair()
        await tv.transport.setCondition(.noAccount)
        let id = try await phone.add(phone.m3u)
        await phone.flush()
        await phone.deliver([phone, tv])
        #expect(await eventually { tv.coordinator.awaitingCredentials == [id] })
        await tv.transport.setCondition(.available)
        await tv.active()
        #expect(await eventually { tv.coordinator.awaitingCredentials.isEmpty })
        #expect(await eventually { await tv.loading.channelCalls >= 1 })
    }

    @Test func aManualEntryOnTheTVWritesTheKeychainAndUploadsWithNoDuplicateSource() async throws {
        let (phone, tv) = await pair()
        let id = try await tv.add(tv.xtream)
        #expect(await tv.password(of: id) == "pw-secret-1")
        let record = try #require(try await tv.transport.fetch(id))
        #expect(!record.isDeleted)
        await tv.flush()
        await tv.deliver([phone, tv])
        #expect(await eventually { phone.sources.sources.map(\.id) == [id] })
        #expect(await eventually { await phone.password(of: id) == "pw-secret-1" })
        #expect(phone.sources.sources.count == 1 && tv.sources.sources.count == 1)
    }

    @Test func aLocalDeleteTombstonesTheCloudRecordButASyncOffDeleteLeavesItAlone() async throws {
        let (phone, tv) = await pair()
        let kept = try await phone.add(phone.xtream)
        let dropped = try await phone.add(phone.m3u)
        #expect(try await phone.transport.fetch(kept) != nil)
        #expect(try await phone.transport.fetch(dropped) != nil)

        await phone.sources.delete(dropped)
        await phone.coordinator.waitForRefreshes()
        #expect(try await phone.transport.fetch(dropped)?.isDeleted == true)

        await phone.coordinator.setEnabled(false)
        let calls = phone.transport.totalCalls
        await phone.sources.delete(kept)
        await phone.coordinator.waitForRefreshes()
        #expect(phone.transport.totalCalls == calls)  // D3: nothing uploaded or queued
        #expect(try await phone.transport.fetch(kept)?.isDeleted == false)
        _ = tv
    }

    @Test func aSourceAddedBeforeTheInitialSyncIsBoundLocallyAndUploadedOnceTheRecordExists() async throws {
        let cloud = InMemoryCloud()
        let secretsCloud = InMemorySecretsCloud()
        // No synthesized initial sync: the engine waits for the cloud's own.
        let phone = SyncTestDevice(cloud: cloud, secretsCloud: secretsCloud, synthesizesInitialSync: false, cloudInitialSync: true)
        await phone.launch()
        #expect(phone.coordinator.engine.isAwaitingInitialSync)
        let id = try await phone.add(phone.xtream)
        #expect(await phone.password(of: id) == "pw-secret-1")
        #expect(await phone.coordinator.service.mayRequest(sourceID: id))
        #expect(try await phone.transport.fetch(id) == nil)  // no real pair yet: nothing uploaded
        #expect(await phone.coordinator.service.state.configPairs[id]?.isLocalPlaceholder == true)

        phone.cloud.deliverPending()  // the initial sync arrives: the first join
        #expect(await eventually { try! await phone.transport.fetch(id) != nil })
        #expect(await eventually { await phone.coordinator.service.mayRequest(sourceID: id) })
        #expect(await phone.password(of: id) == "pw-secret-1")
    }

    // MARK: Re-delivery

    @Test func aSyncedListThatFailedToSaveIsRedeliveredAndLocalPublishingWaitsForIt() async throws {
        let cloud = InMemoryCloud()
        let secretsCloud = InMemorySecretsCloud()
        let phone = SyncTestDevice(cloud: cloud, secretsCloud: secretsCloud)
        let failing = MarkerFailingFileStore(marker: "Synced Source")
        let tv = SyncTestDevice(cloud: cloud, secretsCloud: secretsCloud, fileStore: failing)
        await phone.launch()
        await tv.launch()
        var draft = phone.m3u
        draft.name = "Synced Source"
        let id = try await phone.add(draft)
        await phone.flush()
        await phone.deliver([phone, tv])
        for _ in 0..<80 { await Task.yield() }
        #expect(tv.sources.sources.isEmpty)  // the save failed and was rolled back

        // While the apply is pending nothing local is published: a favorite edit stays dirty.
        let before = tv.kvs.totalWrites
        tv.toggleFavorite("LATER")
        await tv.flush()
        #expect(tv.kvs.totalWrites == before)

        await failing.setFailing(false)
        await tv.active()  // the next trigger re-delivers
        #expect(await eventually { tv.sources.sources.map(\.id) == [id] })
        await tv.flush()
        #expect(await eventually { tv.kvs.totalWrites > before })
        // The source was never read as a local deletion.
        await tv.deliver([phone, tv])
        for _ in 0..<40 { await Task.yield() }
        #expect(phone.sources.sources.map(\.id) == [id])
    }

    // MARK: The inert host

    @Test func theDemoAndTestHostCoordinatorIsInertAndNeverUsesTheRealAdapters() async {
        let device = SyncTestDevice(cloud: InMemoryCloud(), secretsCloud: InMemorySecretsCloud())
        let inert = SyncCoordinator.disabled(preferences: device.preferences, sources: device.sources, matches: device.matches)
        #expect(inert.isInert)
        #expect(inert.store is InMemoryKeyValueSyncStore)
        #expect(inert.transport is InMemorySecretsTransport)
        #expect(inert.availability == .disabled && !inert.isEnabled)
        await inert.start()
        await inert.handleScenePhase(.active)
        #expect(device.sources.credentialGate == nil)
        #expect(device.preferences.onLocalChange == nil)
    }

    @Test func startInstallsTheHooksAndTheGateOnlyAfterTheStoresLoaded() async {
        let device = SyncTestDevice(cloud: InMemoryCloud(), secretsCloud: InMemorySecretsCloud())
        #expect(device.sources.credentialGate == nil)
        await device.launch()
        #expect(device.sources.credentialGate != nil)
        #expect(device.sources.hasLoaded && device.preferences.onLocalChange != nil)
    }
}
