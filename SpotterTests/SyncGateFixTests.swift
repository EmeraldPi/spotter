import CloudSync
import Foundation
import SpotterModels
import Storage
import Testing
@testable import Spotter

/// The sync gate fix at the coordinator boundary: cloud contact (cached content, signals, the one wake), zero-stamp
/// seeding over a real coordinator, the account-change barrier, and the secrets interplay of seeded pairs.
/// Every device here runs with `synthesizesInitialSync: false`, so nothing hands it a handshake.
@MainActor
struct SyncGateFixTests {
    private let espn = NetworkRef(key: "espn", displayName: "ESPN")

    // MARK: Fixtures

    private func isUpToDate(_ availability: SyncAvailability) -> Bool {
        if case .upToDate = availability { return true }
        return false
    }

    private func body<D: Codable & Sendable>(_ type: D.Type, _ key: String, _ device: SyncTestDevice) -> D? {
        guard let data = device.kvs.data(forKey: key), case .readable(let envelope) = SyncEnvelope<D>.read(data) else { return nil }
        return envelope.body
    }

    private func sourcesDoc(_ device: SyncTestDevice) -> SourcesSyncDocument? { body(SourcesSyncDocument.self, SyncKeys.sources, device) }
    private func prefsDoc(_ device: SyncTestDevice) -> PreferencesSyncDocument? { body(PreferencesSyncDocument.self, SyncKeys.preferences, device) }
    private func overridesDoc(_ device: SyncTestDevice) -> OverridesSyncDocument? { body(OverridesSyncDocument.self, SyncKeys.overrides, device) }

    /// A zero-stamp EMPTY seed written by `writer`, either enveloped (a virgin device on the fixed engine) or as
    /// raw document bytes (what the DEBUG probe wrote).
    private func writeEmptySeed(_ raw: InMemoryKeyValueSyncStore, writer: DeviceID, enveloped: Bool) throws {
        let stamp = SyncStamp(millis: 0, counter: 0, device: writer)
        func put<D: Codable & Sendable>(_ document: D, _ key: String) throws {
            raw.set(
                enveloped ? try SyncCoding.encode(SyncEnvelope(writer: writer, body: document)) : try SyncCoding.encode(document),
                forKey: key)
        }
        try put(PreferencesSyncDocument.seeded(from: Preferences(), stamp: stamp), SyncKeys.preferences)
        try put(SourcesSyncDocument.seeded(from: [], stamp: stamp), SyncKeys.sources)
        try put(OverridesSyncDocument.seeded(from: MatchOverrides(), stamp: stamp), SyncKeys.overrides)
    }

    private func streamMatch(_ source: SourceID) -> StreamMatch {
        StreamMatch(
            channel: Channel(
                id: ChannelID(sourceID: source, key: "p"), sourceID: source, name: "ESPN p", normalizedName: "espn p",
                streamURL: URL(string: "http://stream.example.com/p.ts")!),
            sourceName: "Home", sourceOrder: 0, kind: .broadcast, score: 100, network: espn, programme: nil)
    }

    /// A full local library: a favorite, `.dark`, a source, a pin and an exclusion.
    @discardableResult
    private func prepareLibrary(_ device: SyncTestDevice) async throws -> SourceID {
        device.toggleFavorite("1")
        device.preferences.setAppearance(.dark)
        let id = try await device.add(device.m3u)
        device.matches.pin(streamMatch(id), to: espn)
        device.matches.markWrongGame(ChannelID(sourceID: id, key: "w"), gameID: "g1")
        return id
    }

    private func device(
        _ cloud: InMemoryCloud, _ secretsCloud: InMemorySecretsCloud = InMemorySecretsCloud(), silent: Bool = false
    ) -> SyncTestDevice {
        SyncTestDevice(cloud: cloud, secretsCloud: secretsCloud, synthesizesInitialSync: false, prefilledSilently: silent)
    }

    /// Waits until the device's wake is armed, then lets the bounded wait elapse.
    private func fireWake(_ device: SyncTestDevice) async {
        #expect(await eventually { await device.contactSleeper.pending == 1 })
        await device.contactSleeper.fire()
    }

    // MARK: H1: an empty enveloped seed must not clobber a full library

    @Test func anEmptyEnvelopedSeedNeverClobbersAFullLibrary() async throws {
        let cloud = InMemoryCloud(), secrets = InMemorySecretsCloud()
        try writeEmptySeed(cloud.device(), writer: .new(), enveloped: true)
        let tv = device(cloud, secrets, silent: true)
        let phone = device(cloud, secrets, silent: true)
        await tv.launch()
        await phone.loadStores()
        let id = try await prepareLibrary(phone)
        await phone.startSync()

        #expect(isUpToDate(phone.coordinator.availability))
        #expect(phone.coordinator.engine.cloudContact == .cachedContent)
        #expect(await phone.contactSleeper.requests == 0)  // no wake: the cache opened the gate
        // The cloud now holds every phone record, favorite, pin and exclusion; the phone's stores are untouched.
        #expect(sourcesDoc(phone)?.sources.map(\.id) == [id])
        let prefs = try #require(prefsDoc(phone)).preferences
        #expect(prefs.favoriteTeams.map(\.key.teamID) == ["1"])
        #expect(prefs.appearance == .dark)
        let overrides = try #require(overridesDoc(phone)).overrides(liveSources: nil, pruneBefore: .distantPast)
        #expect(overrides.pins.count == 1)
        #expect(overrides.exclusions.count == 1)
        #expect(phone.favorites == ["1"])
        #expect(phone.preferences.preferences.appearance == .dark)
        #expect(phone.sources.sources.map(\.id) == [id])
        // The TV receives the change and shows the phone's library.
        cloud.deliverPending()
        #expect(await eventually {
            tv.favorites == ["1"] && tv.preferences.preferences.appearance == .dark && tv.sources.sources.map(\.id) == [id]
        })
    }

    // MARK: H1b: the field shape (raw, un-enveloped probe bytes)

    @Test func rawProbeBytesAreSeededOverByThePhoneAndTheTVJoinsAfterDelivery() async throws {
        let cloud = InMemoryCloud(), secrets = InMemorySecretsCloud()
        try writeEmptySeed(cloud.device(), writer: .new(), enveloped: false)
        let tv = device(cloud, secrets, silent: true)  // its cache holds the raw bytes; it has not launched yet
        let phone = device(cloud, secrets, silent: true)
        await phone.loadStores()
        let id = try await prepareLibrary(phone)
        await phone.startSync()

        #expect(phone.coordinator.engine.cloudContact == .cachedContent)
        #expect(isUpToDate(phone.coordinator.availability))
        #expect(sourcesDoc(phone)?.sources.map(\.id) == [id])  // the raw bytes were replaced by a readable document
        cloud.deliverPending()
        await tv.launch()
        #expect(await eventually {
            tv.favorites == ["1"] && tv.preferences.preferences.appearance == .dark && tv.sources.sources.map(\.id) == [id]
        })
    }

    // MARK: H2: a virgin device waits, settles, and the next device joins without clobbering

    @Test func aVirginDeviceSettlesAndALaterFullLibraryJoinsWithoutClobbering() async throws {
        let cloud = InMemoryCloud(), secrets = InMemorySecretsCloud()
        let tv = device(cloud, secrets)
        await tv.launch()
        #expect(tv.coordinator.availability == .syncing)
        #expect(tv.kvs.totalWrites == 0)
        #expect(await tv.contactSleeper.requests == 1)
        await fireWake(tv)
        #expect(await eventually { tv.coordinator.engine.cloudContact == .settled && isUpToDate(tv.coordinator.availability) })
        #expect(tv.kvs.totalWrites > 0)

        let phone = device(cloud, secrets, silent: true)
        await phone.loadStores()
        let id = try await prepareLibrary(phone)
        await phone.startSync()
        #expect(phone.coordinator.engine.cloudContact == .cachedContent)
        #expect(prefsDoc(phone)?.preferences.appearance == .dark)  // the phone's non-default scalar beats the seed's default
        #expect(sourcesDoc(phone)?.sources.map(\.id) == [id])
        cloud.deliverPending()
        #expect(await eventually {
            tv.favorites == ["1"] && tv.preferences.preferences.appearance == .dark && tv.sources.sources.map(\.id) == [id]
        })
        #expect(phone.favorites == ["1"] && phone.preferences.preferences.appearance == .dark)  // no clobber
    }

    // MARK: H3: a prefilled cache means no stall

    @Test func aPrefilledCacheIsUpToDateAtLaunchWithoutAnySignal() async throws {
        let cloud = InMemoryCloud(), secrets = InMemorySecretsCloud()
        let other = device(cloud, secrets)
        await other.loadStores()
        try await prepareLibrary(other)
        await other.startSync()
        await fireWake(other)
        #expect(await eventually { isUpToDate(other.coordinator.availability) })

        let phone = device(cloud, secrets, silent: true)
        await phone.launch()
        let snapshot = await phone.coordinator.diagnosticsSnapshot()
        #expect(isUpToDate(phone.coordinator.availability))
        #expect(snapshot.lastKVSNotification == nil)  // no notification ever arrived
        #expect(phone.coordinator.engine.cloudContact == .cachedContent)
        #expect(snapshot.cloudContact == .cachedContent)
        #expect(!SyncDiagnosticsPresentation.showsWaitingHelp(snapshot))
        #expect(phone.favorites == ["1"])
    }

    // MARK: H4: an account switch still resets to pull-only
    //
    // One device, no peer, and the `.accountChange` is injected through `handleRemote` itself: the fake never emits it
    // (`cloud.switchAccount()` empties the caches, nothing calls `deliverPending()`), so there is exactly one delivery
    // path, no stray notification, and every assertion samples after the handler has COMPLETED.

    private func singleJoined() async throws -> (SyncTestDevice, InMemoryCloud) {
        let cloud = InMemoryCloud()
        let phone = SyncTestDevice(cloud: cloud, secretsCloud: InMemorySecretsCloud())  // synthesizes the handshake
        await phone.launch()
        try await phone.add(phone.m3u)
        phone.toggleFavorite("1")
        await phone.flush()
        #expect(phone.kvs.totalWrites > 0)
        return (phone, cloud)
    }

    private let accountChange = KeyValueSyncChange(reason: .accountChange, keys: SyncKeys.all)

    /// Holds the coordinator's serial gate until the returned closure runs.
    private func holdGate(_ device: SyncTestDevice) async -> () async -> Void {
        let holder = ManualSleeper()
        let gate = device.coordinator.gate
        Task { @MainActor in await gate.run { try? await holder.sleep(.zero) } }
        #expect(await eventually { await holder.pending == 1 })
        return { await holder.fire() }
    }

    @Test func aNewFingerprintResetsToPullOnlyAndAnEditLiftsTheHold() async throws {
        let (phone, cloud) = try await singleJoined()
        let writes = phone.kvs.totalWrites
        cloud.switchAccount()
        phone.probe.state = .available(fingerprint: Data([9, 9, 9]))
        await phone.coordinator.handleRemote(accountChange)  // returns only when the whole handler completed
        #expect(phone.kvs.totalWrites == writes)
        #expect(phone.coordinator.engine.isPushHeld)
        #expect(phone.coordinator.pendingSwitch == nil)
        #expect(phone.favorites == ["1"] && phone.sources.sources.count == 1)  // stores keep their content
        #expect(!phone.coordinator.engine.isAwaitingCloudContact)  // the account change is contact
        phone.toggleFavorite("2")
        await phone.flush()
        #expect(!phone.coordinator.engine.isPushHeld)
        #expect(phone.kvs.totalWrites > writes)
    }

    @Test func aSameFingerprintReplacementWritesNothingThroughHandlerCompletionAndKeepsThePendingEdit() async throws {
        let (phone, cloud) = try await singleJoined()
        phone.toggleFavorite("7")  // unreported: the debounce is held, so the edit is dirty
        let writes = phone.kvs.totalWrites
        cloud.switchAccount()  // identical fingerprint, replaced cache, the old gate still open
        await phone.coordinator.handleRemote(accountChange)
        #expect(phone.kvs.totalWrites == writes)  // zero through completion
        #expect(phone.coordinator.engine.isPushHeld)
        #expect(phone.favorites.contains("7"))  // preserved locally
        #expect(phone.coordinator.engine.cloudContact == .signal)
        await phone.flush()  // neither a background flush nor a foreground refresh replays it
        await phone.active()
        #expect(phone.kvs.totalWrites == writes)
        #expect(phone.coordinator.engine.isPushHeld)
        phone.toggleFavorite("8")  // a NEW explicit edit releases the hold and reports both
        await phone.flush()
        #expect(!phone.coordinator.engine.isPushHeld)
        #expect(phone.kvs.totalWrites > writes)
        let pushed = try #require(prefsDoc(phone)).preferences.favoriteTeams.map(\.key.teamID)
        #expect(pushed.contains("7") && pushed.contains("8"))
    }

    @Test func aWritePassAlreadyQueuedBehindTheGateFindsTheSwitchFirst() async throws {
        let (phone, cloud) = try await singleJoined()
        phone.toggleFavorite("7")  // dirty: a queued flush would push it into the replaced account
        let writes = phone.kvs.totalWrites
        let epoch = phone.coordinator.engine.contactEpoch
        let release = await holdGate(phone)
        let queuedFlush = Task { @MainActor in await phone.flush() }  // write-capable, parks before the switch is known
        #expect(await eventually { phone.coordinator.gate.waitingCount == 1 })
        cloud.switchAccount()  // same fingerprint
        let handler = Task { @MainActor in await phone.coordinator.handleRemote(accountChange) }
        #expect(await eventually { phone.coordinator.pendingSwitch != nil })  // known before the gate frees up
        await release()
        await queuedFlush.value
        await handler.value
        #expect(phone.kvs.totalWrites == writes)  // zero writes through the completion of BOTH
        #expect(phone.coordinator.engine.isPushHeld)
        #expect(phone.coordinator.pendingSwitch == nil)
        #expect(phone.favorites.contains("7"))
        // The announcement was consumed ONCE: the queued flush ran the switch, the handler did not queue it again.
        #expect(phone.coordinator.engine.contactEpoch == epoch + 1)
    }

    @Test func anAnnouncementArrivingDuringAnInFlightPassIsAppliedOnceByTheFencedPush() async throws {
        let (phone, cloud) = try await singleJoined()
        let epoch = phone.coordinator.engine.contactEpoch
        phone.toggleFavorite("7")  // a write pass is about to run...
        var announced = false
        phone.coordinator.afterSnapshotForTesting = {  // ...and the announcement lands while it is in flight
            guard !announced else { return }
            announced = true
            cloud.switchAccount()
            phone.coordinator.announceSwitch(accountChange)
        }
        let writes = phone.kvs.totalWrites
        await phone.flush()
        phone.coordinator.afterSnapshotForTesting = nil
        #expect(announced)
        #expect(phone.kvs.totalWrites == writes)  // the in-flight push was fenced
        #expect(phone.coordinator.engine.contactEpoch == epoch + 1)  // the fenced push applied the switch
        #expect(phone.coordinator.engine.isPushHeld)
        await phone.active()  // the coordinator's own entry runs: the engine already consumed this announcement
        #expect(phone.coordinator.pendingSwitch == nil)
        #expect(phone.coordinator.engine.contactEpoch == epoch + 1)  // exactly ONE bump for ONE announcement
        #expect(phone.kvs.totalWrites == writes)
        #expect(phone.favorites.contains("7"))
    }

    @Test func aNewerSwitchAnnouncedWhileTheToggleOffDrainsAnOlderOneIsNotReappliedOnReEnable() async throws {
        let (phone, cloud) = try await singleJoined()
        let epoch = phone.coordinator.engine.contactEpoch
        // An older switch is parked behind a blocked delivery.
        phone.coordinator.failDeliveryForTesting = true
        phone.coordinator.pendingApply = SyncCoordinator.PendingApply(
            sources: phone.sources.sources, effects: SyncCoordinator.applyEffects(SourceSyncEffects()), delivered: false)
        cloud.switchAccount()
        await phone.coordinator.handleRemote(accountChange)
        #expect(phone.coordinator.pendingSwitch != nil)
        phone.coordinator.failDeliveryForTesting = false
        phone.coordinator.pendingApply = nil
        // Turning sync off drains the older one; a newer announcement lands while the engine reads its snapshot.
        var announcedNewer = false
        phone.coordinator.afterSnapshotForTesting = {
            guard !announcedNewer else { return }
            announcedNewer = true
            phone.coordinator.announceSwitch(accountChange)
        }
        await phone.coordinator.setEnabled(false)
        phone.coordinator.afterSnapshotForTesting = nil
        #expect(announcedNewer)
        #expect(!phone.coordinator.isEnabled)
        #expect(phone.coordinator.engine.contactEpoch == epoch + 1)  // one switch consumed BOTH announcements
        // The newer announcement's own handler now runs while sync is off: already consumed, nothing remembered.
        await phone.coordinator.gate.run { await phone.coordinator.runPendingSwitchLocked() }
        #expect(phone.coordinator.pendingSwitch == nil)
        #expect(await phone.coordinator.stateStore.load().state.bases["engine.pendingSwitch"] == nil)
        await phone.coordinator.setEnabled(true)
        #expect(phone.coordinator.isEnabled)
        #expect(phone.coordinator.engine.contactEpoch == epoch + 1)  // re-enabling does NOT bump again
        // A genuinely new switch received while off survives and applies exactly once on re-enable.
        await phone.coordinator.setEnabled(false)
        await phone.coordinator.handleRemote(accountChange)
        #expect(await phone.coordinator.stateStore.load().state.bases["engine.pendingSwitch"] != nil)
        await phone.coordinator.setEnabled(true)
        #expect(phone.coordinator.engine.contactEpoch == epoch + 2)
        #expect(phone.coordinator.engine.isPushHeld)
    }

    @Test func aSwitchStillBlockedWhenTheProcessEndsIsEnforcedAfterTheRelaunch() async throws {
        let (phone, cloud) = try await singleJoined()
        phone.toggleFavorite("7")
        phone.coordinator.failDeliveryForTesting = true
        phone.coordinator.pendingApply = SyncCoordinator.PendingApply(
            sources: phone.sources.sources, effects: SyncCoordinator.applyEffects(SourceSyncEffects()), delivered: false)
        cloud.switchAccount()  // same fingerprint: the probe cannot tell
        // Account B already holds content (another device's), and the replaced cache has it.
        let other = SyncTestDevice(cloud: cloud, secretsCloud: InMemorySecretsCloud())
        await other.launch()
        other.toggleFavorite("5")
        await other.flush()
        await phone.coordinator.handleRemote(accountChange)  // returns with the switch parked (delivery blocked)
        #expect(phone.coordinator.pendingSwitch != nil)
        // The fence is DURABLE before the handler returned.
        #expect(await phone.coordinator.stateStore.load().state.bases["engine.pendingSwitch"] != nil)
        phone.coordinator.stop()
        await phone.preferences.waitForSaves()
        cloud.deliverPending()  // B's content reaches the cache; the process ends before it is ever processed
        _ = phone.kvs.base.takeDeliveredChanges()
        let relaunched = SyncTestDevice(
            cloud: cloud, secretsCloud: InMemorySecretsCloud(), root: phone.root, secrets: phone.secrets, flag: phone.flag,
            synthesizesInitialSync: false, prefilledSilently: true)
        await relaunched.launch()
        await relaunched.active()
        #expect(relaunched.coordinator.engine.isPushHeld)  // pull-only despite the trusted-looking cache
        #expect(relaunched.kvs.totalWrites == 0)  // nothing of account A reaches account B
        #expect(relaunched.favorites.contains("7"))
    }

    @Test func everyOutboundFenceStaysActiveThroughTheEditPersistenceAndTheHoldInstallation() async throws {
        let (phone, cloud) = try await singleJoined()
        phone.toggleFavorite("7")  // dirty: the edit is recorded durably before the pass
        let tombstone = SecretRecord.tombstone(sourceID: .new(), stamp: SyncStamp(millis: 1, counter: 0, device: .new()))
        var samples: [(allowed: Bool, held: Bool, parked: Bool)] = []
        phone.coordinator.afterSnapshotForTesting = {
            samples.append((phone.coordinator.mayUpload(tombstone), phone.coordinator.engine.isPushHeld, phone.coordinator.pendingSwitch != nil))
        }
        cloud.switchAccount()
        await phone.coordinator.handleRemote(accountChange)
        phone.coordinator.afterSnapshotForTesting = nil
        #expect(samples.count >= 2)  // the edit's recording and the forced switch pass both read a snapshot
        #expect(samples.allSatisfy { !$0.allowed })  // a queued deletion is fenced at every point of the handoff
        #expect(samples.contains { !$0.held && $0.parked })  // including the window before the hold exists
        #expect(phone.coordinator.pendingSwitch == nil && phone.coordinator.engine.isPushHeld)
    }

    @Test func aBlockedDeliveryKeepsTheSwitchAheadOfEveryWriteCapableCall() async throws {
        let (phone, cloud) = try await singleJoined()
        phone.toggleFavorite("7")  // a dirty edit AND a blocked delivery
        phone.coordinator.failDeliveryForTesting = true
        phone.coordinator.pendingApply = SyncCoordinator.PendingApply(
            sources: phone.sources.sources, effects: SyncCoordinator.applyEffects(SourceSyncEffects()), delivered: false)
        let writes = phone.kvs.totalWrites
        cloud.switchAccount()
        await phone.coordinator.handleRemote(accountChange)  // completes with the switch parked
        #expect(phone.coordinator.pendingSwitch != nil)
        #expect(phone.kvs.totalWrites == writes)
        await phone.flush()
        await phone.active()
        #expect(phone.kvs.totalWrites == writes)
        #expect(phone.coordinator.pendingSwitch != nil)
        phone.coordinator.failDeliveryForTesting = false  // the delivery unblocks: the switch runs first, pull-only
        phone.coordinator.pendingApply = nil
        await phone.flush()
        #expect(phone.coordinator.pendingSwitch == nil)
        #expect(phone.kvs.totalWrites == writes)
        #expect(phone.coordinator.engine.isPushHeld)
        #expect(phone.coordinator.engine.cloudContact == .signal)
        #expect(phone.favorites.contains("7"))
        phone.toggleFavorite("8")  // only a new explicit edit releases the hold
        await phone.flush()
        #expect(!phone.coordinator.engine.isPushHeld)
        #expect(phone.kvs.totalWrites > writes)
    }

    @Test func aPreSwitchEditAndTheHoldSurviveARelaunch() async throws {
        let (phone, cloud) = try await singleJoined()
        phone.toggleFavorite("7")  // never reported before the switch
        cloud.switchAccount()
        await phone.coordinator.handleRemote(accountChange)
        #expect(phone.coordinator.engine.isPushHeld)
        await phone.preferences.waitForSaves()
        // A relaunch: same files and flag, a fresh process over the replaced account's (empty) cache.
        let relaunched = SyncTestDevice(
            cloud: cloud, secretsCloud: InMemorySecretsCloud(), root: phone.root, secrets: phone.secrets, flag: phone.flag,
            synthesizesInitialSync: false, prefilledSilently: true)
        await relaunched.launch()
        await relaunched.active()
        #expect(relaunched.favorites.contains("7"))  // the older stored preferences did not replace the edit
        #expect(relaunched.favorites.contains("1"))
        #expect(relaunched.coordinator.engine.isPushHeld)  // the hold is durable
        #expect(relaunched.kvs.totalWrites == 0)
        await fireWake(relaunched)  // the replaced account's cache is empty: the bounded wait opens the gate
        #expect(await eventually { relaunched.coordinator.engine.cloudContact == .settled })
        #expect(relaunched.kvs.totalWrites == 0)  // settled but still pull-only
        relaunched.toggleFavorite("8")
        await relaunched.flush()
        #expect(!relaunched.coordinator.engine.isPushHeld)
        let pushed = try #require(prefsDoc(relaunched)).preferences.favoriteTeams.map(\.key.teamID)
        #expect(pushed.contains("7") && pushed.contains("8"))
    }

    @Test func aSiblingThatFillsTheCacheSilentlyAfterArmingIsJoinedByTheWakeNotSkipped() async throws {
        let cloud = InMemoryCloud(), secrets = InMemorySecretsCloud()
        let writer = DeviceID.new()
        let raw = cloud.device()
        raw.set(
            try SyncCoding.encode(SyncEnvelope(
                writer: writer, body: SourcesSyncDocument.seeded(from: [], stamp: SyncStamp(millis: 0, counter: 0, device: writer)))),
            forKey: SyncKeys.sources)
        raw.set(
            try SyncCoding.encode(SyncEnvelope(
                writer: writer, body: OverridesSyncDocument.seeded(from: MatchOverrides(), stamp: SyncStamp(millis: 0, counter: 0, device: writer)))),
            forKey: SyncKeys.overrides)
        let phone = device(cloud, secrets, silent: true)  // cache: sources and overrides; preferences is the last sibling
        await phone.loadStores()
        phone.toggleFavorite("1")
        await phone.startSync()
        #expect(await phone.contactSleeper.requests == 1)  // armed through the partial cache
        // The sibling reaches the cache with no notification at all, after the wake was armed.
        let theirs = FavoriteTeam(key: TeamKey(leagueID: "nba", teamID: "9"), displayName: "9", abbreviation: "9")
        let remotePrefs = PreferencesSyncDocument.seeded(
            from: Preferences(favoriteTeams: [theirs], appearance: .light), stamp: SyncStamp(millis: 5, counter: 0, device: writer))
        raw.set(try SyncCoding.encode(SyncEnvelope(writer: writer, body: remotePrefs)), forKey: SyncKeys.preferences)
        cloud.silentlyRefill(phone.kvs.base)
        #expect(phone.kvs.data(forKey: SyncKeys.preferences) != nil)
        #expect(phone.coordinator.engine.hasDeferredKeys)
        await fireWake(phone)
        #expect(await eventually { prefsDoc(phone)?.preferences.favoriteTeams.map(\.key.teamID).sorted() == ["1", "9"] })  // joined
        #expect(prefsDoc(phone)?.preferences.appearance == .light)
        #expect(await eventually { phone.favorites == ["1", "9"] })
        #expect(await eventually { !phone.coordinator.engine.needsContactWake })
    }

    // MARK: H5: a deletion made while the gate waits

    @Test func aDeletionBeforeContactSurvivesTheSettleSeedAndAFailedPushRetry() async throws {
        let cloud = InMemoryCloud()
        let phone = device(cloud)
        await phone.launch()
        let doomed = try await phone.add(phone.m3u)
        let kept = try await phone.add(
            SourceDraft(name: "Keep", kind: .m3u, m3uURL: "http://example.com/k.m3u?token=tok-secret-3"))
        await phone.sources.delete(doomed)
        await phone.flush()  // hands the deletion to the engine while the gate is closed
        #expect(phone.kvs.totalWrites == 0)
        let held = await phone.coordinator.stateStore.load().state.bases["engine.pendingDeletes"]
        #expect(held != nil)  // the engine's durable intent survives the coordinator handoff

        cloud.quotaExceeded = true  // the first settle pass is rejected
        await fireWake(phone)
        #expect(await eventually { phone.coordinator.availability == .problem(.quotaExceeded) })
        #expect(await phone.coordinator.stateStore.load().state.bases["engine.pendingDeletes"] != nil)
        #expect(phone.sources.sources.map(\.id) == [kept])

        cloud.quotaExceeded = false
        await phone.active()  // the retry
        #expect(await eventually { sourcesDoc(phone)?.tombstones[doomed] != nil })
        #expect(sourcesDoc(phone)?.sources.map(\.id) == [kept])
        #expect(phone.sources.sources.map(\.id) == [kept])
        #expect(await eventually { await phone.coordinator.stateStore.load().state.bases["engine.pendingDeletes"] == nil })
    }

    // MARK: Quota while the gate is closed

    @Test func quotaWhileTheGateIsClosedDoesNotOpenItButAServerChangeDoes() async throws {
        let cloud = InMemoryCloud()
        let phone = device(cloud)
        await phone.launch()
        phone.coordinator.stop()
        await phone.coordinator.handleRemote(KeyValueSyncChange(reason: .quotaViolation, keys: SyncKeys.all))
        #expect(phone.coordinator.engine.isAwaitingCloudContact)
        #expect(phone.coordinator.availability == .problem(.quotaExceeded))
        #expect(phone.kvs.totalWrites == 0)
        await phone.coordinator.handleRemote(KeyValueSyncChange(reason: .serverChange, keys: SyncKeys.all))
        #expect(!phone.coordinator.engine.isAwaitingCloudContact)
        #expect(phone.coordinator.engine.cloudContact == .signal)
    }

    // MARK: H6: the wake lifecycle

    @Test func oneWakeIsArmedPerEpochAndNoneWhenSomethingElseOpenedTheGate() async throws {
        let cloud = InMemoryCloud()
        let virgin = device(cloud)
        await virgin.launch()
        #expect(await virgin.contactSleeper.requests == 1)
        await virgin.active()  // a foreground refresh must not arm a second wake for the same epoch
        #expect(await virgin.contactSleeper.requests == 1)

        let synthesizing = SyncTestDevice(cloud: InMemoryCloud(), secretsCloud: InMemorySecretsCloud())
        await synthesizing.launch()
        #expect(await synthesizing.contactSleeper.requests == 0)

        let cached = InMemoryCloud()
        try writeEmptySeed(cached.device(), writer: .new(), enveloped: true)
        let silent = device(cached, silent: true)
        await silent.launch()
        #expect(await silent.contactSleeper.requests == 0)
    }

    @Test func stopCancelsTheWakeAndALateFireDoesNothing() async throws {
        let cloud = InMemoryCloud()
        let phone = device(cloud)
        await phone.launch()
        #expect(await eventually { await phone.contactSleeper.pending == 1 })
        phone.coordinator.stop()
        #expect(await eventually { await phone.contactSleeper.pending == 0 })
        await phone.contactSleeper.fire()
        for _ in 0..<40 { await Task.yield() }
        #expect(phone.kvs.totalWrites == 0)
        #expect(phone.coordinator.engine.isAwaitingCloudContact)
    }

    @Test func disablingAndReEnablingLeavesExactlyOneLiveWake() async throws {
        let cloud = InMemoryCloud()
        let phone = device(cloud)
        await phone.launch()
        await phone.coordinator.setEnabled(false)
        await fireWake(phone)  // the wake runs while disabled and does nothing
        #expect(await eventually { phone.coordinator.contactWakeTask == nil })
        #expect(phone.kvs.totalWrites == 0)
        await phone.coordinator.setEnabled(true)
        #expect(await phone.contactSleeper.requests == 2)  // exactly one new wake
        await fireWake(phone)
        #expect(await eventually { phone.coordinator.engine.cloudContact == .settled })
    }

    @Test func anUnavailableAccountDoesNotCountAsSettledAndTheNextRefreshRearms() async throws {
        let cloud = InMemoryCloud()
        let phone = device(cloud)
        phone.probe.state = .unavailable
        await phone.launch()
        await fireWake(phone)
        #expect(await eventually { phone.coordinator.contactWakeTask == nil })
        #expect(phone.coordinator.engine.isAwaitingCloudContact)
        phone.probe.state = .available(fingerprint: Data([1, 2, 3]))
        await phone.active()
        #expect(await phone.contactSleeper.requests == 2)
        await fireWake(phone)
        #expect(await eventually { phone.coordinator.engine.cloudContact == .settled })
    }

    @Test func aSwitchSupersedesTheOldEpochsWakeWithoutAStalePass() async throws {
        let cloud = InMemoryCloud()
        let phone = device(cloud)
        await phone.launch()
        #expect(await eventually { await phone.contactSleeper.pending == 1 })
        phone.probe.state = .available(fingerprint: Data([7, 7, 7]))
        await phone.active()  // detects the switch: new epoch, new wake, the old one cancelled
        #expect(await phone.contactSleeper.requests == 2)
        #expect(await eventually { await phone.contactSleeper.pending == 1 })
        await phone.contactSleeper.fire()
        #expect(await eventually { phone.coordinator.engine.cloudContact == .settled })
        #expect(phone.kvs.totalWrites == 0)  // pull-only after the switch
        #expect(phone.coordinator.engine.isPushHeld)
    }

    @Test func aWakeParkedBehindTheGateDoesNothingAfterStop() async throws {
        let cloud = InMemoryCloud()
        let phone = device(cloud)
        await phone.launch()
        #expect(await eventually { await phone.contactSleeper.pending == 1 })
        let release = await holdGate(phone)
        await phone.contactSleeper.fire()  // the wake resumes and parks behind the held gate
        #expect(await eventually { phone.coordinator.gate.waitingCount == 1 })
        let parked = try #require(phone.coordinator.contactWakeTask)
        phone.coordinator.stop()
        await release()
        await parked.value  // the cancelled wake has finished completely: only now do effects count
        #expect(phone.kvs.totalWrites == 0)
        #expect(phone.coordinator.engine.isAwaitingCloudContact)
        #expect(!phone.coordinator.engine.hasSettledContact)
        #expect(phone.coordinator.contactWakeTask == nil)
    }

    @Test func aSupersededWakeNeverRunsTheSecretsWorkEvenIfTheEngineSettledMeanwhile() async throws {
        let cloud = InMemoryCloud()
        let phone = device(cloud)
        await phone.launch()
        #expect(await eventually { await phone.contactSleeper.pending == 1 })
        let epoch = phone.coordinator.engine.contactEpoch
        let release = await holdGate(phone)
        await phone.contactSleeper.fire()
        #expect(await eventually { phone.coordinator.gate.waitingCount == 1 })
        let parked = try #require(phone.coordinator.contactWakeTask)
        phone.coordinator.stop()  // superseded: its token is void
        // The engine settles through another path while the wake is parked (the engine gate is separate).
        _ = await phone.coordinator.engine.settleContact(epoch: epoch, local: phone.coordinator.snapshotProvider)
        #expect(phone.coordinator.engine.hasSettledContact)
        let calls = phone.transport.totalCalls
        await release()
        await parked.value
        #expect(phone.transport.totalCalls == calls)  // no secrets cycle ran on the engine's flag
    }

    @Test func aWakeParkedBehindASwitchIsReplacedAndTheReplacementEpochAndHoldAreOnDisk() async throws {
        let cloud = InMemoryCloud()
        let phone = device(cloud)
        await phone.launch()
        #expect(await eventually { await phone.contactSleeper.pending == 1 })
        let epoch = phone.coordinator.engine.contactEpoch
        phone.probe.state = .available(fingerprint: Data([6, 6, 6]))
        let release = await holdGate(phone)
        Task { @MainActor in await phone.coordinator.handleScenePhase(.active) }  // parks first: it will find the switch
        #expect(await eventually { phone.coordinator.gate.waitingCount == 1 })
        await phone.contactSleeper.fire()  // the old epoch's wake parks second
        #expect(await eventually { phone.coordinator.gate.waitingCount == 2 })
        await release()
        #expect(await eventually { phone.coordinator.engine.contactEpoch > epoch })
        #expect(await eventually { await phone.contactSleeper.requests == 2 })  // the replacement wake
        #expect(await eventually { await phone.contactSleeper.pending == 1 })
        #expect(await eventually { phone.coordinator.gate.waitingCount == 0 })
        #expect(phone.kvs.totalWrites == 0)  // the stale wake ran no pass
        #expect(phone.coordinator.engine.isAwaitingCloudContact)
        let disk = await phone.coordinator.stateStore.load().state
        #expect(disk.accountFingerprint == Data([6, 6, 6]))
        #expect(disk.bases["engine.pushHold"] != nil)
    }

    @Test func aWakeThatFindsTheNewFingerprintItselfLeavesASuccessor() async throws {
        let cloud = InMemoryCloud()
        let phone = device(cloud)
        await phone.launch()
        #expect(await eventually { await phone.contactSleeper.pending == 1 })
        let epoch = phone.coordinator.engine.contactEpoch
        phone.probe.state = .available(fingerprint: Data([5, 5, 5]))  // no refresh, no event: only the wake looks
        await phone.contactSleeper.fire()
        #expect(await eventually { phone.coordinator.engine.contactEpoch > epoch })
        #expect(await eventually { await phone.contactSleeper.requests == 2 })  // the successor
        #expect(await eventually { await phone.contactSleeper.pending == 1 })
        #expect(phone.coordinator.engine.isAwaitingCloudContact)
        #expect(phone.kvs.totalWrites == 0)
        let disk = await phone.coordinator.stateStore.load().state
        #expect(disk.accountFingerprint == Data([5, 5, 5]))
        #expect(disk.bases["engine.pushHold"] != nil)
        await phone.contactSleeper.fire()  // and the successor settles the new epoch (pull-only)
        #expect(await eventually { phone.coordinator.engine.cloudContact == .settled })
        #expect(phone.kvs.totalWrites == 0)
    }

    @Test func aWakeThatMeetsABlockedDeliveryWaitsAndTheNextRefreshRearmsIt() async throws {
        let cloud = InMemoryCloud()
        let phone = device(cloud)
        await phone.launch()
        phone.coordinator.failDeliveryForTesting = true
        phone.coordinator.pendingApply = SyncCoordinator.PendingApply(
            sources: phone.sources.sources, effects: SyncCoordinator.applyEffects(SourceSyncEffects()), delivered: false)
        await fireWake(phone)
        #expect(await eventually { phone.coordinator.contactWakeTask == nil })
        #expect(phone.coordinator.engine.isAwaitingCloudContact)  // nothing settled
        #expect(phone.kvs.totalWrites == 0)
        phone.coordinator.failDeliveryForTesting = false
        phone.coordinator.pendingApply = nil
        await phone.active()
        #expect(await phone.contactSleeper.requests == 2)  // re-armed once delivery works again
        await fireWake(phone)
        #expect(await eventually { phone.coordinator.engine.cloudContact == .settled })
    }

    // MARK: Secrets: a seeded pair is a real binding

    @Test func aFullLibrarySeedLetsTheTVObtainMatchingCredentials() async throws {
        let cloud = InMemoryCloud(), secrets = InMemorySecretsCloud()
        let phone = device(cloud, secrets)
        await phone.launch()
        let id = try await phone.add(phone.xtream)  // bound under a local placeholder while the gate waits
        #expect(await phone.coordinator.service.state.configPairs[id]?.isLocalPlaceholder == true)
        await fireWake(phone)
        #expect(await eventually { phone.coordinator.engine.cloudContact == .settled })
        #expect(await eventually {
            await phone.coordinator.service.state.configPairs[id]?.isSeed == true
        })
        #expect(await phone.coordinator.service.state.configPairs[id]?.isLocalPlaceholder == false)
        #expect(await eventually { (try? await phone.transport.fetch(id)) != nil })
        let record = try #require(try await phone.transport.fetch(id))
        #expect(record.configStamps?.isSeed == true)  // the uploaded pair is the seed pair
        #expect(record.configStamps == ConfigStamps(try #require(sourcesDoc(phone)?.records[id])))
        #expect(await phone.coordinator.service.mayRequest(sourceID: id))

        let tv = device(cloud, secrets, silent: true)
        await tv.launch()
        #expect(await eventually { tv.sources.sources.map(\.id) == [id] })
        #expect(await eventually { await tv.password(of: id) == "pw-secret-1" })
        #expect(await eventually { await tv.coordinator.service.mayRequest(sourceID: id) })
    }

    @Test func aLaterRemoteConnectionChangeBlocksTheOldCredentialsInsteadOfRevalidating() async throws {
        let cloud = InMemoryCloud(), secrets = InMemorySecretsCloud()
        let phone = device(cloud, secrets)
        await phone.launch()
        let id = try await phone.add(phone.xtream)
        await fireWake(phone)
        #expect(await eventually { (try? await phone.transport.fetch(id)) != nil })
        let tv = device(cloud, secrets, silent: true)
        await tv.launch()
        #expect(await eventually { await tv.coordinator.service.mayRequest(sourceID: id) && tv.sources.sources.count == 1 })
        #expect(await tv.coordinator.service.state.configPairs[id]?.isSeed == true)

        // The phone changes the server but its new credentials never reach the cloud.
        phone.transport.setCondition(.offline)
        var draft = try #require(await phone.sources.draft(for: id))
        draft.xtreamServer = "other.example.com:8080"
        try await phone.sources.update(id, with: draft)
        await phone.coordinator.flushNow()
        cloud.deliverPending()
        #expect(await eventually { await tv.coordinator.service.state.configPairs[id]?.isSeed == false })
        #expect(await tv.coordinator.service.mayRequest(sourceID: id) == false)  // blocked, not auto-revalidated
        #expect(await tv.password(of: id) == "pw-secret-1")  // the old credentials are still stored, just unusable
    }

    @Test func malformedProbeBytesAreSeededOverAndTheCredentialsReachTheTVToo() async throws {
        let cloud = InMemoryCloud(), secrets = InMemorySecretsCloud()
        let raw = cloud.device()
        let phone = device(cloud, secrets)
        await phone.launch()
        let id = try await phone.add(phone.xtream)  // validated under a placeholder while nothing is known
        #expect(await phone.coordinator.service.state.configPairs[id]?.isLocalPlaceholder == true)
        try writeEmptySeed(raw, writer: .new(), enveloped: false)  // the probe's raw bytes arrive afterwards
        cloud.deliverPending()
        #expect(await eventually { phone.coordinator.engine.cloudContact != nil })  // a signal or the filled cache, whichever evaluates first
        #expect(await eventually { sourcesDoc(phone)?.sources.map(\.id) == [id] })  // readable envelope replaced the raw bytes
        #expect(await eventually { (try? await phone.transport.fetch(id)) != nil })
        let record = try #require(try await phone.transport.fetch(id))
        #expect(record.configStamps?.isSeed == true)

        let tv = device(cloud, secrets, silent: true)
        await tv.launch()
        #expect(await eventually { tv.sources.sources.map(\.id) == [id] })
        #expect(await eventually { await tv.password(of: id) == "pw-secret-1" })
    }

    @Test func aHeldSwitchAdoptsTheSeedLocallyButUploadsNoCredentials() async throws {
        let cloud = InMemoryCloud(), secrets = InMemorySecretsCloud()
        let phone = device(cloud, secrets)
        await phone.launch()
        let id = try await phone.add(phone.xtream)  // validated under a placeholder before the switch
        phone.probe.state = .available(fingerprint: Data([4, 4, 4]))
        await phone.active()  // the switch is found: hold, new epoch
        #expect(await eventually { await phone.contactSleeper.pending == 1 })
        await phone.contactSleeper.fire()
        #expect(await eventually { phone.coordinator.engine.cloudContact == .settled })
        await phone.coordinator.waitForRefreshes()
        // The seed is adopted locally (validation stays available) but nothing leaves the device.
        #expect(phone.coordinator.engine.isPushHeld)
        #expect(phone.kvs.totalWrites == 0)
        await phone.active()
        #expect(phone.transport.saveCount == 0)
        #expect(try await phone.transport.fetch(id) == nil)
        #expect(await phone.coordinator.service.mayRequest(sourceID: id))
        // The user's next explicit edit publishes the binding, and only then do the credentials follow.
        phone.toggleFavorite("1")
        await phone.flush()
        #expect(!phone.coordinator.engine.isPushHeld)
        await phone.active()
        #expect(await eventually { (try? await phone.transport.fetch(id)) != nil })
    }

    // MARK: Outbound fence: each queued record, at send time

    @Test func aQueuedCredentialRecordWaitsThroughAParkedSwitchTheHoldAndTheUnpublishedBinding() async throws {
        let (phone, cloud) = try await singleJoined()
        let id = try await phone.add(phone.xtream)
        await phone.flush()
        await phone.active()
        #expect(await eventually { (try? await phone.transport.fetch(id)) != nil })
        // A credential-only edit while offline: validated and queued, not sent.
        phone.transport.setCondition(.offline)
        var draft = try #require(await phone.sources.draft(for: id))
        draft.xtreamPassword = "pw-secret-NEW"
        try await phone.sources.update(id, with: draft)
        await phone.coordinator.waitForRefreshes()
        phone.transport.setCondition(.available)
        #expect(await phone.coordinator.service.pendingUploads == 1)
        let saves = phone.transport.saveCount

        // The switch is parked (a blocked delivery) and the replaced cache is empty: nothing may drain.
        phone.coordinator.failDeliveryForTesting = true
        phone.coordinator.pendingApply = SyncCoordinator.PendingApply(
            sources: phone.sources.sources, effects: SyncCoordinator.applyEffects(SourceSyncEffects()), delivered: false)
        cloud.switchAccount()
        await phone.coordinator.handleRemote(accountChange)
        #expect(phone.coordinator.pendingSwitch != nil)
        await phone.coordinator.flushSecrets()
        await phone.coordinator.secretsCycle()
        #expect(phone.transport.saveCount == saves)
        #expect(await phone.coordinator.service.pendingUploads == 1)
        // The switch runs (pull-only, hold installed): still nothing.
        phone.coordinator.failDeliveryForTesting = false
        phone.coordinator.pendingApply = nil
        await phone.flush()
        #expect(phone.coordinator.pendingSwitch == nil && phone.coordinator.engine.isPushHeld)
        await phone.coordinator.flushSecrets()
        #expect(phone.transport.saveCount == saves)
        // The explicit edit publishes the binding; only then does the retained credential edit follow.
        phone.toggleFavorite("2")
        await phone.flush()
        #expect(!phone.coordinator.engine.isPushHeld)
        await phone.coordinator.flushSecrets()
        #expect(await eventually { phone.transport.saveCount > saves })
        #expect(await phone.coordinator.service.pendingUploads == 0)
    }

    @Test func aQueuedDeletionWaitsThroughAParkedSwitchAndTheHoldLikeALiveRecord() async throws {
        let (phone, cloud) = try await singleJoined()
        let id = try await phone.add(phone.xtream)
        await phone.flush()
        await phone.active()
        #expect(await eventually { (try? await phone.transport.fetch(id)) != nil })  // the upload proof exists
        phone.transport.setCondition(.offline)
        await phone.sources.delete(id)  // the tombstone is queued, not sent
        await phone.coordinator.waitForRefreshes()
        phone.transport.setCondition(.available)
        #expect(await phone.coordinator.service.pendingUploads == 1)
        let saves = phone.transport.saveCount
        phone.coordinator.failDeliveryForTesting = true
        phone.coordinator.pendingApply = SyncCoordinator.PendingApply(
            sources: phone.sources.sources, effects: SyncCoordinator.applyEffects(SourceSyncEffects()), delivered: false)
        cloud.switchAccount()
        await phone.coordinator.handleRemote(accountChange)
        #expect(phone.coordinator.pendingSwitch != nil)
        await phone.coordinator.flushSecrets()
        #expect(phone.transport.saveCount == saves)
        phone.coordinator.failDeliveryForTesting = false
        phone.coordinator.pendingApply = nil
        await phone.flush()
        #expect(phone.coordinator.engine.isPushHeld)
        await phone.coordinator.flushSecrets()
        #expect(phone.transport.saveCount == saves)  // still queued: the hold is on
        phone.toggleFavorite("2")
        await phone.flush()
        await phone.coordinator.flushSecrets()
        #expect(await eventually { phone.transport.saveCount > saves })
        #expect(await phone.coordinator.service.pendingUploads == 0)
    }

    @Test func aValidatedEditBlockedByQuotaIsRecoveredFromDurableIntentAfterARelaunch() async throws {
        let (phone, cloud) = try await singleJoined()
        let id = try await phone.add(phone.xtream)
        await phone.flush()
        await phone.active()
        #expect(await eventually { (try? await phone.transport.fetch(id)) != nil })  // a prior watermark exists
        cloud.quotaExceeded = true
        var draft = try #require(await phone.sources.draft(for: id))
        draft.xtreamServer = "other.example.com:8080"
        try await phone.sources.update(id, with: draft)
        await phone.flush()
        await phone.coordinator.waitForRefreshes()
        #expect(await phone.coordinator.service.pendingUploads == 1)  // validated, queued, unpublished
        phone.coordinator.stop()
        await phone.preferences.waitForSaves()
        // The process ends between validation and quota recovery: the in-memory queue is gone.
        let relaunched = SyncTestDevice(
            cloud: cloud, secretsCloud: phone.secretsCloud, root: phone.root, secrets: phone.secrets, flag: phone.flag,
            synthesizesInitialSync: false, prefilledSilently: true)
        await relaunched.launch()
        #expect(await relaunched.coordinator.service.pendingUploads == 0)
        let saves = relaunched.transport.saveCount
        await relaunched.active()
        #expect(relaunched.transport.saveCount == saves)  // quota still blocks the binding: nothing is sent
        cloud.quotaExceeded = false
        await relaunched.active()
        await relaunched.coordinator.waitForRefreshes()
        #expect(await eventually { relaunched.transport.saveCount > saves })
        let record = try #require(try await relaunched.transport.fetch(id))
        #expect(record.configStamps == ConfigStamps(try #require(sourcesDoc(relaunched)?.records[id])))  // the NEW binding
        #expect(await relaunched.coordinator.service.pendingUploads == 0)
    }

    // MARK: Credential replay after a crash: confirm or retry the ORIGINAL intent, never mint a newer stamp

    /// A phone with an uploaded Xtream source, then an offline credential edit (its intent stamp is persisted before
    /// anything is sent) and a "crash". Returns the relaunch-ready pieces and the persisted intent.
    private func crashedAfterStagingACredentialEdit() async throws -> (
        phone: SyncTestDevice, cloud: InMemoryCloud, id: SourceID, intent: SyncStamp, record: SecretRecord
    ) {
        let (phone, cloud) = try await singleJoined()
        let id = try await phone.add(phone.xtream)
        await phone.flush()
        await phone.active()
        #expect(await eventually { (try? await phone.transport.fetch(id)) != nil })
        phone.transport.setCondition(.offline)  // the new credentials are validated and staged, not sent
        var draft = try #require(await phone.sources.draft(for: id))
        draft.xtreamPassword = "pw-secret-NEW"
        try await phone.sources.update(id, with: draft)
        await phone.coordinator.waitForRefreshes()
        let state = await phone.coordinator.service.state
        let intent = try #require(state.localIntentStamps[id])
        let pair = try #require(state.configPairs[id])
        #expect(intent > (state.appliedStamps[id] ?? intent) || state.appliedStamps[id] == nil)  // owed
        let source = try #require(phone.sources.sources.first { $0.id == id })
        let payload = try #require(SecretPayload.make(secrets: SourceSecrets(xtreamPassword: "pw-secret-NEW"), source: source))
        let record = SecretRecord.live(sourceID: id, payload: payload, configStamps: pair, stamp: intent)
        phone.coordinator.stop()  // the process ends here
        await phone.preferences.waitForSaves()
        return (phone, cloud, id, intent, record)
    }

    private func relaunch(_ phone: SyncTestDevice, _ cloud: InMemoryCloud) async -> SyncTestDevice {
        let relaunched = SyncTestDevice(
            cloud: cloud, secretsCloud: phone.secretsCloud, root: phone.root, secrets: phone.secrets, flag: phone.flag,
            synthesizesInitialSync: false, prefilledSilently: true)
        await relaunched.launch()
        await relaunched.active()
        await relaunched.coordinator.waitForRefreshes()
        return relaunched
    }

    /// A phone with an uploaded Xtream source (so a credential edit has a prior watermark).
    private func phoneWithUploadedSource() async throws -> (SyncTestDevice, SourceID) {
        let (phone, _) = try await singleJoined()
        let id = try await phone.add(phone.xtream)
        await phone.flush()
        await phone.active()
        #expect(await eventually { (try? await phone.transport.fetch(id)) != nil })
        return (phone, id)
    }

    private func editPassword(_ phone: SyncTestDevice, _ id: SourceID) async throws {
        var draft = try #require(await phone.sources.draft(for: id))
        draft.xtreamPassword = "pw-secret-NEW"
        try await phone.sources.update(id, with: draft)
    }

    @Test func aCompetingSecretsCycleCannotSendTheEditWhileItsIntentSaveIsParked() async throws {
        let (phone, id) = try await phoneWithUploadedSource()
        let holder = ManualSleeper()
        var armed = true
        phone.coordinator.stageIntentGateForTesting = {  // the write-ahead save is "in flight"
            guard armed else { return }
            armed = false
            try? await holder.sleep(.zero)
        }
        let saves = phone.transport.saveCount
        try await editPassword(phone, id)
        #expect(await eventually { await holder.pending == 1 })
        let intent = try #require(await phone.coordinator.service.state.localIntentStamps[id])
        // Independent secrets work meanwhile: the queue flush and the sweep (which sees the intent as owed).
        await phone.coordinator.flushSecrets()
        await phone.coordinator.secretsCycle()
        #expect(phone.transport.saveCount == saves)  // nothing was sent
        #expect(await phone.coordinator.service.pendingUploads == 0)  // the record is not even visible to the outbox
        await holder.fire()  // the save completes
        await phone.coordinator.waitForRefreshes()
        #expect(await eventually { phone.transport.saveCount == saves + 1 })
        #expect(try await phone.transport.fetch(id)?.stamp == intent)  // exactly the persisted stamp
        phone.coordinator.stageIntentGateForTesting = nil
    }

    @Test func theWriteAheadAcknowledgementIsOnlyEverGivenForTheStampThatIsTheCurrentIntent() async throws {
        let (phone, id) = try await phoneWithUploadedSource()
        try await editPassword(phone, id)
        await phone.coordinator.waitForRefreshes()
        let intent = try #require(await phone.coordinator.service.state.localIntentStamps[id])
        let older = SyncStamp(millis: intent.millis - 1, counter: intent.counter, device: intent.device)
        #expect(await phone.coordinator.persistIntentDurably(id: id, stamp: older) == false)  // the intent moved on
        #expect(await phone.coordinator.persistIntentDurably(id: .new(), stamp: intent) == false)  // another source
        #expect(await phone.coordinator.persistIntentDurably(id: id, stamp: intent) == true)  // the current stamp
        #expect(SyncSecretStateFile.load(from: phone.root.appending(path: "sync-secrets.json")).localIntentStamps[id] == intent)
    }

    @Test func aFailedIntentSaveSendsNothingAndTheRetryReusesTheExactStamp() async throws {
        let (phone, id) = try await phoneWithUploadedSource()
        let file = phone.root.appending(path: "sync-secrets.json")
        try? FileManager.default.removeItem(at: file)
        try FileManager.default.createDirectory(at: file, withIntermediateDirectories: false)  // every save now fails
        let saves = phone.transport.saveCount
        try await editPassword(phone, id)
        await phone.coordinator.waitForRefreshes()
        let intent = try #require(await phone.coordinator.service.state.localIntentStamps[id])
        #expect(phone.transport.saveCount == saves)  // a send never precedes a successful save
        #expect(await phone.coordinator.service.pendingUploads == 0)
        // The disk recovers; the next cycle retries the SAME intent and only then sends.
        try FileManager.default.removeItem(at: file)
        await phone.coordinator.secretsCycle()
        #expect(await eventually { phone.transport.saveCount == saves + 1 })
        #expect(try await phone.transport.fetch(id)?.stamp == intent)  // the exact stamp, none newer
        #expect(await phone.coordinator.service.state.localIntentStamps[id] == intent)
        #expect(SyncSecretStateFile.load(from: file).localIntentStamps[id] == intent)  // and it is durable now
    }

    @Test func aCredentialUploadThatLandedBeforeItsConfirmationWasSavedIsConfirmedNotRewritten() async throws {
        let (phone, cloud, id, intent, record) = try await crashedAfterStagingACredentialEdit()
        // CloudKit accepted the record, the process died before the local confirmation was saved.
        try await InMemorySecretsTransport(cloud: phone.secretsCloud).save(record)
        let relaunched = await relaunch(phone, cloud)
        #expect(relaunched.transport.saveCount == 0)  // nothing was rewritten
        #expect(try await relaunched.transport.fetch(id)?.stamp == intent)  // the published credential is untouched
        let state = await relaunched.coordinator.service.state
        #expect(state.appliedStamps[id] == intent)  // the watermark moved: confirmed
        #expect(state.uploadedSources.contains(id))
        #expect(await relaunched.coordinator.service.pendingUploads == 0)
        await relaunched.active()  // and it stays settled: no later cycle re-publishes it
        #expect(relaunched.transport.saveCount == 0)
    }

    @Test func aCredentialIntentThatNeverLandedIsRetriedWithItsOriginalStamp() async throws {
        let (phone, cloud, id, intent, _) = try await crashedAfterStagingACredentialEdit()
        let relaunched = await relaunch(phone, cloud)  // online again; CloudKit still holds the OLD record
        #expect(await eventually { relaunched.transport.saveCount == 1 })
        #expect(try await relaunched.transport.fetch(id)?.stamp == intent)  // the same stamp, not a newer one
        #expect(await relaunched.coordinator.service.state.appliedStamps[id] == intent)
        #expect(await relaunched.coordinator.service.pendingUploads == 0)
    }

    @Test func aPeersNewerCredentialEditIsNeverSupersededByTheReplay() async throws {
        let (phone, cloud, id, intent, record) = try await crashedAfterStagingACredentialEdit()
        let peerStamp = SyncStamp(millis: intent.millis + 1, counter: 0, device: .new())  // newer than ours, older than any fresh stamp
        let source = try #require(phone.sources.sources.first { $0.id == id })
        let peerPayload = try #require(SecretPayload.make(secrets: SourceSecrets(xtreamPassword: "pw-from-peer"), source: source))
        let peer = SecretRecord.live(sourceID: id, payload: peerPayload, configStamps: record.configStamps!, stamp: peerStamp)
        try await InMemorySecretsTransport(cloud: phone.secretsCloud).save(peer)  // a peer edited in between
        let relaunched = await relaunch(phone, cloud)
        #expect(relaunched.transport.saveCount == 0)  // our stale intent was not written over it
        #expect(try await relaunched.transport.fetch(id)?.stamp == peerStamp)
    }

    @Test func aValidatedEditIsRetainedWhenQuotaBlocksItsBindingAndSentOnceTheMetadataPublishes() async throws {
        let (phone, cloud) = try await singleJoined()
        let id = try await phone.add(phone.xtream)
        await phone.flush()
        await phone.active()
        #expect(await eventually { (try? await phone.transport.fetch(id)) != nil })  // a prior watermark exists
        let saves = phone.transport.saveCount
        // The server changes while the key-value store rejects writes: the new binding cannot publish.
        cloud.quotaExceeded = true
        var draft = try #require(await phone.sources.draft(for: id))
        draft.xtreamServer = "other.example.com:8080"
        try await phone.sources.update(id, with: draft)
        await phone.flush()
        await phone.coordinator.waitForRefreshes()
        #expect(phone.coordinator.availability == .problem(.quotaExceeded))
        #expect(phone.transport.saveCount == saves)  // not sent for an unpublished binding...
        #expect(await phone.coordinator.service.pendingUploads == 1)  // ...but retained, not dropped
        // The quota clears; the metadata publishes; the retained edit goes out with the NEW pair.
        cloud.quotaExceeded = false
        await phone.active()
        await phone.coordinator.waitForRefreshes()
        #expect(await eventually { phone.transport.saveCount > saves })
        let record = try #require(try await phone.transport.fetch(id))
        #expect(record.configStamps == ConfigStamps(try #require(sourcesDoc(phone)?.records[id])))
        #expect(await phone.coordinator.service.pendingUploads == 0)
    }
}
