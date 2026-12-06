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

    private func joinedPair() async throws -> (SyncTestDevice, SyncTestDevice, InMemoryCloud) {
        let cloud = InMemoryCloud(), secrets = InMemorySecretsCloud()
        let phone = SyncTestDevice(cloud: cloud, secretsCloud: secrets)  // synthesizes the handshake
        let tv = SyncTestDevice(cloud: cloud, secretsCloud: secrets)
        await phone.launch()
        await tv.launch()
        try await phone.add(phone.m3u)
        phone.toggleFavorite("1")
        await phone.flush()
        cloud.deliverPending()
        #expect(await eventually { tv.favorites == ["1"] && tv.sources.sources.count == 1 })
        // Quiesce: no echo of the TV's reply may still be queued for the phone when the test switches accounts
        // (a stray `.serverChange` would detect the switch first and make the wait below vacuous).
        for _ in 0..<4 { await phone.deliver([phone, tv]) }
        _ = phone.kvs.base.takeDeliveredChanges()
        return (phone, tv, cloud)
    }

    /// The listener is the single delivery path in these tests (a manual `handleRemote` beside a live listener could
    /// deliver the same change twice and re-install the hold after the edit lifted it).
    private func waitForSwitch(_ phone: SyncTestDevice) async {
        #expect(await eventually { phone.coordinator.pendingSwitch == nil && phone.coordinator.engine.isPushHeld })
    }

    @Test func aNewFingerprintResetsToPullOnlyAndAnEditLiftsTheHold() async throws {
        let (phone, _, cloud) = try await joinedPair()
        let writes = phone.kvs.totalWrites
        cloud.switchAccount()
        phone.probe.state = .available(fingerprint: Data([9, 9, 9]))
        cloud.deliverPending()
        await waitForSwitch(phone)
        #expect(phone.kvs.totalWrites == writes)  // no write
        #expect(phone.favorites == ["1"] && phone.sources.sources.count == 1)  // stores keep their content
        #expect(!phone.coordinator.engine.isAwaitingCloudContact)  // the account change is contact
        phone.toggleFavorite("2")
        await phone.flush()
        #expect(!phone.coordinator.engine.isPushHeld)
        #expect(phone.kvs.totalWrites > writes)
    }

    @Test func aSameFingerprintReplacementWritesNothingKeepsThePendingEditAndKeepsTheHold() async throws {
        let (phone, _, cloud) = try await joinedPair()
        phone.toggleFavorite("7")  // unreported: the debounce is held, so the edit is dirty
        let writes = phone.kvs.totalWrites
        cloud.switchAccount()  // identical fingerprints, replaced cache, gate open
        cloud.deliverPending()
        await waitForSwitch(phone)
        // Zero writes through the switch pass: the pre-switch edit never lifts the hold.
        #expect(phone.kvs.totalWrites == writes)
        #expect(phone.favorites.contains("7"))  // preserved locally
        #expect(phone.coordinator.engine.cloudContact == .signal)
        // Background flushes and foreground refreshes do not replay it either.
        await phone.flush()
        await phone.active()
        #expect(phone.kvs.totalWrites == writes)
        #expect(phone.coordinator.engine.isPushHeld)
        // A NEW explicit edit releases the hold and reports both edits.
        phone.toggleFavorite("8")
        await phone.flush()
        #expect(!phone.coordinator.engine.isPushHeld)
        #expect(phone.kvs.totalWrites > writes)
        let pushed = try #require(prefsDoc(phone)).preferences.favoriteTeams.map(\.key.teamID)
        #expect(pushed.contains("7") && pushed.contains("8"))
    }

    @Test func aBlockedDeliveryKeepsTheSwitchAheadOfEveryWriteCapableCall() async throws {
        let (phone, _, cloud) = try await joinedPair()
        phone.toggleFavorite("7")  // a dirty edit AND a blocked delivery
        phone.coordinator.failDeliveryForTesting = true
        phone.coordinator.pendingApply = SyncCoordinator.PendingApply(
            sources: phone.sources.sources, effects: SyncCoordinator.applyEffects(SourceSyncEffects()), delivered: false)
        let writes = phone.kvs.totalWrites
        cloud.switchAccount()  // identical fingerprints, replaced cache, old gate still open
        cloud.deliverPending()
        #expect(await eventually { phone.coordinator.pendingSwitch != nil })  // parked, not lost
        // Write-capable triggers while blocked reach the engine with nothing.
        await phone.flush()
        await phone.active()
        #expect(phone.kvs.totalWrites == writes)
        #expect(phone.coordinator.pendingSwitch != nil)
        // The delivery unblocks: the switch runs first, pull-only, and nothing is written.
        phone.coordinator.failDeliveryForTesting = false
        phone.coordinator.pendingApply = nil
        await phone.flush()
        #expect(phone.coordinator.pendingSwitch == nil)
        #expect(phone.kvs.totalWrites == writes)
        #expect(phone.coordinator.engine.isPushHeld)
        #expect(phone.coordinator.engine.cloudContact == .signal)
        #expect(phone.favorites.contains("7"))
        // Only a new explicit edit releases the hold.
        phone.toggleFavorite("8")
        await phone.flush()
        #expect(!phone.coordinator.engine.isPushHeld)
        #expect(phone.kvs.totalWrites > writes)
    }

    // MARK: A partial cache: a populated-but-undelivered sibling and a genuinely absent one

    @Test func aPartialCacheJoinsTheDeliveredSiblingAndTheWakeSeedsOnlyTheAbsentOne() async throws {
        let cloud = InMemoryCloud(), secrets = InMemorySecretsCloud()
        let writer = DeviceID.new()
        let raw = cloud.device()
        let zero = SyncStamp(millis: 0, counter: 0, device: writer)
        raw.set(try SyncCoding.encode(SyncEnvelope(writer: writer, body: SourcesSyncDocument.seeded(from: [], stamp: zero))), forKey: SyncKeys.sources)
        let phone = device(cloud, secrets, silent: true)  // its cache holds the sources key only
        // The server gains a populated preferences document the phone has not received.
        let theirs = FavoriteTeam(key: TeamKey(leagueID: "nba", teamID: "9"), displayName: "9", abbreviation: "9")
        let remotePrefs = PreferencesSyncDocument.seeded(
            from: Preferences(favoriteTeams: [theirs], appearance: .light),
            stamp: SyncStamp(millis: 5, counter: 0, device: writer))
        raw.set(try SyncCoding.encode(SyncEnvelope(writer: writer, body: remotePrefs)), forKey: SyncKeys.preferences)
        await phone.loadStores()
        phone.toggleFavorite("1")
        await phone.startSync()

        #expect(phone.coordinator.engine.cloudContact == .cachedContent)
        #expect(await phone.contactSleeper.requests == 1)  // armed although contact is open: the per-key fallback
        // Deferred: nothing is written for the keys the cache lacks.
        #expect(phone.kvs.writes(for: SyncKeys.preferences) == 0)
        #expect(phone.kvs.writes(for: SyncKeys.overrides) == 0)
        // The sibling's own delivery arrives first: it is joined, never overwritten.
        cloud.deliverPending()
        #expect(await eventually { prefsDoc(phone)?.preferences.favoriteTeams.map(\.key.teamID).sorted() == ["1", "9"] })
        #expect(prefsDoc(phone)?.preferences.appearance == .light)
        #expect(phone.kvs.writes(for: SyncKeys.overrides) == 0)  // the absent one still waits
        // The wake is the fallback that finally seeds the genuinely absent sibling.
        await fireWake(phone)
        #expect(await eventually { overridesDoc(phone) != nil })
        #expect(phone.coordinator.engine.cloudContact == .cachedContent)
        #expect(prefsDoc(phone)?.preferences.appearance == .light)
        #expect(await eventually { !phone.coordinator.engine.needsContactWake })
        #expect(isUpToDate(phone.coordinator.availability))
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

    /// Holds the coordinator's serial gate until `release()` (a parked wake or refresh queues behind it).
    private func holdGate(_ device: SyncTestDevice) async -> () async -> Void {
        let holder = ManualSleeper()
        let gate = device.coordinator.gate
        Task { @MainActor in await gate.run { try? await holder.sleep(.zero) } }
        #expect(await eventually { await holder.pending == 1 })
        return { await holder.fire() }
    }

    @Test func aWakeParkedBehindTheGateDoesNothingAfterStop() async throws {
        let cloud = InMemoryCloud()
        let phone = device(cloud)
        await phone.launch()
        #expect(await eventually { await phone.contactSleeper.pending == 1 })
        let release = await holdGate(phone)
        await phone.contactSleeper.fire()  // the wake resumes and parks behind the held gate
        #expect(await eventually { phone.coordinator.gate.waitingCount == 1 })
        phone.coordinator.stop()
        await release()
        #expect(await eventually { phone.coordinator.gate.waitingCount == 0 })
        for _ in 0..<20 { await Task.yield() }
        #expect(phone.kvs.totalWrites == 0)
        #expect(phone.coordinator.engine.isAwaitingCloudContact)
        #expect(phone.coordinator.contactWakeTask == nil)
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
}
