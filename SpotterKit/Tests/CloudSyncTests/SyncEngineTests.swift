import Foundation
import SpotterModels
import Testing

@testable import CloudSync

@MainActor
struct SyncEngineTests {
    typealias F = SyncFixtures

    private static func kvsDevice(_ cloud: InMemoryCloud, _ id: DeviceID, _ clock: ClockBox, local: SyncSnapshot = SyncSnapshot())
        -> SyncTestDevice
    {
        SyncTestDevice(cloud: cloud, id: id, clock: clock, local: local)
    }

    // MARK: stamps and state persistence

    @Test func firstStartPersistsStateBeforeAnyTick() async throws {
        let cloud = InMemoryCloud(), clock = ClockBox()
        let a = Self.kvsDevice(cloud, F.devA, clock)
        #expect(!FileManager.default.fileExists(atPath: a.file.path))  // nothing was pre-saved by the fixture
        await a.start(awaitInitialSync: false)  // gated: no tick can have happened yet
        let loaded = await a.store.load()
        #expect(FileManager.default.fileExists(atPath: a.file.path))
        #expect(loaded.state.lastStamp == nil)  // the state was saved before any stamp was issued
        // The device ID the first save wrote is the one a restart reads back.
        let restarted = a.restarted()
        await restarted.start(awaitInitialSync: false)
        #expect(await restarted.store.load().state.device == loaded.state.device)
    }

    @Test func everyTickIsPersistedWriteAhead() async throws {
        let cloud = InMemoryCloud(), clock = ClockBox()
        let a = Self.kvsDevice(cloud, F.devA, clock, local: F.snapshot(favorites: [F.team("nba", "1")]))
        await a.start()
        let afterStart = try #require(await a.store.load().state.lastStamp)
        clock.advance(5)
        await a.edit { $0.preferences.favoriteTeams.append(F.team("nba", "2")) }
        let afterEdit = try #require(await a.store.load().state.lastStamp)
        #expect(afterEdit > afterStart)
        // Every stamp the engine put into a document is at or below the persisted lastStamp.
        let newest = try #require(a.prefsDoc.map(SyncStampScan.newest(in:)))
        #expect(newest <= afterEdit)
    }

    @Test func restartAfterBackwardClockNeverReissuesAStamp() async throws {
        let cloud = InMemoryCloud(), clock = ClockBox()
        let a = Self.kvsDevice(cloud, F.devA, clock, local: F.snapshot(favorites: [F.team("nba", "1")]))
        await a.start()
        clock.advance(1000)
        await a.edit { $0.preferences.favoriteTeams.append(F.team("nba", "2")) }
        let before = try #require(await a.store.load().state.lastStamp)
        clock.date = clock.date.addingTimeInterval(-86_400)  // the wall clock jumps back a day
        let b = a.restarted()
        cloud.deliverPending()
        await b.start()
        await b.edit { $0.preferences.favoriteTeams.append(F.team("nba", "3")) }
        let after = try #require(await b.store.load().state.lastStamp)
        #expect(after > before)
    }

    // MARK: no-ops and idempotence

    @Test func noOpRemoteChangeGivesAnEmptyOutcome() async {
        let cloud = InMemoryCloud(), clock = ClockBox()
        let a = Self.kvsDevice(cloud, F.devA, clock, local: F.snapshot(favorites: [F.team("nba", "1")], sources: [F.source("S")]))
        let b = Self.kvsDevice(cloud, F.devB, clock)
        await a.start()
        cloud.deliverPending()
        await b.start()
        await SyncTestDevice.settle(cloud, [a, b])
        let outcome = await a.deliver(KeyValueSyncChange(reason: .serverChange, keys: SyncKeys.all))
        #expect(outcome.isEmpty)
        #expect(outcome.preferences == nil && outcome.sources == nil && outcome.overrides == nil)
        #expect(outcome.sourceEffects.isEmpty && outcome.newConflicts.isEmpty)
    }

    @Test func noPushWhenCanonicalBytesAreUnchanged() async {
        let cloud = InMemoryCloud(), clock = ClockBox()
        let a = Self.kvsDevice(cloud, F.devA, clock, local: F.snapshot(favorites: [F.team("nba", "1")], sources: [F.source("S")]))
        await a.start()
        let writes = a.kvs.writes
        #expect(writes > 0)
        await a.deliver(KeyValueSyncChange(reason: .serverChange, keys: SyncKeys.all))
        await a.engine.refresh(local: { a.local })
        await a.edit { _ in }  // an edit that changes nothing
        #expect(a.kvs.writes == writes)
    }

    @Test func settlingTwoDevicesStopsWritingAndNeverPingPongs() async {
        let cloud = InMemoryCloud(), clock = ClockBox()
        let a = Self.kvsDevice(cloud, F.devA, clock, local: F.snapshot(favorites: [F.team("nba", "1")], sources: [F.source("A")]))
        let b = Self.kvsDevice(cloud, F.devB, clock, local: F.snapshot(favorites: [F.team("nba", "2")], sources: [F.source("B")]))
        await a.start()
        cloud.deliverPending()
        await b.start()
        await SyncTestDevice.settle(cloud, [a, b])
        let writes = (a.kvs.writes, b.kvs.writes)
        await SyncTestDevice.settle(cloud, [a, b])
        #expect(a.kvs.writes == writes.0 && b.kvs.writes == writes.1)
    }

    // MARK: disabled / unavailable / held

    @Test func disabledTouchesNeitherReadNorWriteAndKeepsStamping() async throws {
        let cloud = InMemoryCloud(), clock = ClockBox()
        let a = Self.kvsDevice(cloud, F.devA, clock, local: F.snapshot(favorites: [F.team("nba", "1")]))
        await a.start()
        _ = try await a.engine.setEnabled(false, local: { a.local })
        #expect(a.engine.availability == .disabled)
        let calls = a.kvs.calls
        clock.advance(10)
        await a.edit { $0.preferences.favoriteTeams.append(F.team("nba", "2")) }
        await a.deliver(KeyValueSyncChange(reason: .serverChange, keys: SyncKeys.all))
        await a.deliver(KeyValueSyncChange(reason: .accountChange, keys: []))
        await a.engine.refresh(local: { a.local })
        await a.restarted().start()
        #expect(a.kvs.calls == calls)  // zero reads, writes and synchronizes
        #expect(a.engine.availability == .disabled)
    }

    @Test func reEnableMergesTheOfflineEditsWithTheCloud() async throws {
        let cloud = InMemoryCloud(), clock = ClockBox()
        let a = Self.kvsDevice(cloud, F.devA, clock, local: F.snapshot(favorites: [F.team("nba", "1")]))
        let b = Self.kvsDevice(cloud, F.devB, clock)
        await a.start()
        cloud.deliverPending()
        await b.start()
        await SyncTestDevice.settle(cloud, [a, b])
        _ = try await a.engine.setEnabled(false, local: { a.local })
        clock.advance(10)
        await a.edit { $0.preferences.favoriteTeams.append(F.team("nba", "2")) }  // stamped locally
        clock.advance(10)
        await b.edit { $0.preferences.favoriteTeams.append(F.team("nba", "3")) }
        await SyncTestDevice.settle(cloud, [a, b])
        #expect(Set(a.local.preferences.favoriteTeams.map(\.key.teamID)) == ["1", "2"])  // still off: nothing arrived
        let outcome = try await a.engine.setEnabled(true, local: { a.local })
        a.apply(outcome)
        await SyncTestDevice.settle(cloud, [a, b])
        let keys = Set(a.local.preferences.favoriteTeams.map(\.key.teamID))
        #expect(keys == ["1", "2", "3"])
        #expect(Set(b.local.preferences.favoriteTeams.map(\.key.teamID)) == keys)
    }

    @Test func unavailableAccountMakesZeroCloudCallsButKeepsStamping() async {
        let cloud = InMemoryCloud(), clock = ClockBox()
        let a = SyncTestDevice(
            cloud: cloud, id: F.devA, clock: clock, local: F.snapshot(favorites: [F.team("nba", "1")]), account: .unavailable)
        await a.start()
        #expect(a.engine.availability == .unavailable)
        await a.edit { $0.preferences.favoriteTeams.append(F.team("nba", "2")) }
        await a.deliver(KeyValueSyncChange(reason: .serverChange, keys: SyncKeys.all))
        #expect(a.kvs.calls == 0)
        #expect(a.engine.availability == .unavailable)
    }

    @Test func unavailableThenAvailableFirstJoinsWithoutRewritingTheCloud() async {
        let cloud = InMemoryCloud(), clock = ClockBox()
        let b = Self.kvsDevice(cloud, F.devB, clock, local: F.snapshot(favorites: [F.team("nba", "9")], appearance: .dark))
        cloud.deliverPending()
        await b.start()
        let a = SyncTestDevice(
            cloud: cloud, id: F.devA, clock: clock, local: F.snapshot(favorites: [F.team("nba", "1")]), account: .unavailable)
        await a.start()
        await a.edit { $0.preferences.favoriteTeams.append(F.team("nba", "2")) }
        a.probe.state = .available(fingerprint: SyncTestDevice.fingerprint)
        cloud.deliverPending()
        let rejoined = await a.engine.refresh(local: { a.local })
        a.apply(rejoined)
        await SyncTestDevice.settle(cloud, [a, b])
        #expect(Set(a.local.preferences.favoriteTeams.map(\.key.teamID)) == ["1", "2", "9"])
        #expect(a.local.preferences.appearance == .dark)  // cloud value, not A's default
        #expect(Set(b.local.preferences.favoriteTeams.map(\.key.teamID)) == ["1", "2", "9"])
    }

    @Test func unreadableConsentHoldsEverythingWithZeroCloudCalls() async {
        let cloud = InMemoryCloud(), clock = ClockBox()
        let flag = InMemorySyncEnabledFlag(value: true)
        await flag.setReadFails(true)
        let a = SyncTestDevice(
            cloud: cloud, id: F.devA, clock: clock, local: F.snapshot(favorites: [F.team("nba", "1")]), flag: flag)
        await a.start()
        await a.edit { $0.preferences.favoriteTeams.append(F.team("nba", "2")) }
        await a.deliver(KeyValueSyncChange(reason: .serverChange, keys: SyncKeys.all))
        #expect(a.kvs.calls == 0)
        #expect(a.engine.availability == .unavailable)
    }

    // MARK: quota and schema

    @Test func quotaRejectionLeavesStoredBytesIdenticalAndRecovers() async {
        let cloud = InMemoryCloud(), clock = ClockBox()
        let a = Self.kvsDevice(cloud, F.devA, clock, local: F.snapshot(favorites: [F.team("nba", "1")]))
        await a.start()
        let before = SyncKeys.all.map { a.kvs.peek($0) }
        cloud.quotaExceeded = true
        clock.advance(5)
        await a.edit { $0.preferences.favoriteTeams.append(F.team("nba", "2")) }
        #expect(SyncKeys.all.map { a.kvs.peek($0) } == before)
        #expect(a.engine.availability == .problem(.quotaExceeded))
        cloud.quotaExceeded = false
        await a.engine.refresh(local: { a.local })
        #expect(a.prefsDoc?.preferences.favoriteTeams.count == 2)
        if case .upToDate = a.engine.availability {} else { Issue.record("expected upToDate, got \(a.engine.availability)") }
    }

    @Test func oversizedDocumentIsNeverWritten() async {
        let cloud = InMemoryCloud(), clock = ClockBox()
        let a = Self.kvsDevice(cloud, F.devA, clock)
        await a.start()
        let before = SyncKeys.all.map { a.kvs.peek($0) }
        await a.edit { $0.sources.append(F.source(String(repeating: "x", count: 300 * 1024))) }
        #expect(SyncKeys.all.map { a.kvs.peek($0) } == before)
        #expect(a.engine.availability == .problem(.quotaExceeded))
    }

    @Test func quotaViolationEventSurfacesAsAvailability() async {
        let cloud = InMemoryCloud(), clock = ClockBox()
        let a = Self.kvsDevice(cloud, F.devA, clock, local: F.snapshot(favorites: [F.team("nba", "1")]))
        await a.start()
        await a.deliver(KeyValueSyncChange(reason: .quotaViolation, keys: []))
        #expect(a.engine.availability == .problem(.quotaExceeded))
    }

    @Test func newerSchemaKeyStaysByteIdenticalAndIsReported() async {
        let cloud = InMemoryCloud(), clock = ClockBox()
        let raw = cloud.device()
        let future = Data(#"{"schema":99,"writer":"00000000-0000-0000-0000-0000000000B2","body":{"unknown":true}}"#.utf8)
        raw.set(future, forKey: SyncKeys.preferences)
        let a = Self.kvsDevice(cloud, F.devA, clock, local: F.snapshot(favorites: [F.team("nba", "1")], sources: [F.source("S")]))
        cloud.deliverPending()
        await a.start()
        await a.deliver(KeyValueSyncChange(reason: .initialSync, keys: [SyncKeys.preferences]))
        clock.advance(5)
        await a.edit { $0.preferences.favoriteTeams.append(F.team("nba", "2")) }
        #expect(a.kvs.peek(SyncKeys.preferences) == future)
        #expect(a.engine.availability == .problem(.newerSchema))
        #expect(a.sourcesDoc?.sources.count == 1)  // the other keys still sync
    }

    // MARK: tombstone pruning and pin hygiene

    @Test func tombstonesOlderThanNinetyDaysArePrunedOnWrite() async throws {
        let cloud = InMemoryCloud(), clock = ClockBox()
        let s = F.source("S"), keep = F.source("Keep")
        let a = Self.kvsDevice(
            cloud, F.devA, clock, local: F.snapshot(favorites: [F.team("nba", "1")], sources: [s, keep], pins: [F.pin("espn", s.id, "c")]))
        await a.start()
        clock.advance(10)
        await a.edit {
            $0.sources.removeAll { $0.id == s.id }
            $0.preferences.favoriteTeams.removeAll()
            $0.overrides = MatchOverrides()
        }
        #expect(try #require(a.sourcesDoc).tombstones[s.id] != nil)
        #expect(try #require(a.prefsDoc).favorites.tombstones.count == 1)
        #expect(try #require(a.overridesDoc).pins.tombstones.count == 1)
        clock.advance(91 * 86_400)
        await a.edit { $0.preferences.appearance = .dark }
        #expect(try #require(a.sourcesDoc).tombstones.isEmpty)
        #expect(try #require(a.prefsDoc).favorites.tombstones.isEmpty)
        #expect(try #require(a.overridesDoc).pins.tombstones.isEmpty)
        #expect(try #require(a.sourcesDoc).sources.map(\.id) == [keep.id])
    }

    @Test func remoteSourceDeletionRecordsPinRemovalsForThatSource() async throws {
        let cloud = InMemoryCloud(), clock = ClockBox()
        let s = F.source("S")
        let a = Self.kvsDevice(cloud, F.devA, clock, local: F.snapshot(sources: [s], pins: [F.pin("espn", s.id, "c")]))
        await a.start()
        // Another writer deletes the source but never touches the overrides document.
        let raw = cloud.device()
        clock.advance(10)
        var doc = try #require(a.sourcesDoc)
        let stamp = SyncStamp(millis: Int64(clock.date.timeIntervalSince1970 * 1000), counter: 0, device: F.devB)
        doc.records[s.id] = nil
        doc.tombstones[s.id] = stamp
        raw.set(try SyncCoding.encode(SyncEnvelope(writer: F.devB, body: doc)), forKey: SyncKeys.sources)
        cloud.deliverPending()
        await a.drain()
        #expect(a.lastOutcome.sourceEffects.deleted == [s.id] || a.local.sources.isEmpty)
        #expect(a.local.sources.isEmpty)
        #expect(a.local.overrides.pins.isEmpty)
        let overrides = try #require(a.overridesDoc)
        #expect(overrides.pins.live.isEmpty)
        #expect(overrides.pins.tombstones.count == 1)
    }

    @Test func localSourceDeletionAlsoRemovesItsPins() async throws {
        let cloud = InMemoryCloud(), clock = ClockBox()
        let s = F.source("S")
        let a = Self.kvsDevice(cloud, F.devA, clock, local: F.snapshot(sources: [s], pins: [F.pin("espn", s.id, "c")]))
        await a.start()
        clock.advance(5)
        // The caller reports the deletion explicitly and leaves the (now orphaned) pin in its overrides.
        await a.edit {
            $0.sources.removeAll()
            $0.deletedSources = [s.id]
        }
        #expect(try #require(a.overridesDoc).pins.live.isEmpty)
        #expect(try #require(a.sourcesDoc).tombstones[s.id] != nil)
    }

    @Test func explicitlyReportedDeletionOfAnUnrecordedSourceIsNotFabricatedAsATombstone() async throws {
        let cloud = InMemoryCloud(), clock = ClockBox()
        let a = Self.kvsDevice(cloud, F.devA, clock, local: F.snapshot(sources: [F.source("S")]))
        await a.start()
        clock.advance(5)
        await a.edit { $0.deletedSources = [SourceID.new()] }
        #expect(try #require(a.sourcesDoc).tombstones.isEmpty)
    }

    // MARK: account fencing (D4)

    @Test func accountSwitchIsPullOnlyUntilTheNextLocalEdit() async throws {
        let cloud = InMemoryCloud(), clock = ClockBox()
        let mine = F.source("Mine")
        let a = Self.kvsDevice(cloud, F.devA, clock, local: F.snapshot(favorites: [F.team("nba", "1")], sources: [mine]))
        await a.start()
        // The user signs into another iCloud account that already has its own library.
        cloud.switchAccount()
        let other = SyncTestDevice(
            cloud: cloud, id: F.devB, clock: clock, local: F.snapshot(favorites: [F.team("nba", "7")], sources: [F.source("Theirs")]),
            account: .available(fingerprint: Data(repeating: 9, count: 32)))
        await other.start()
        let serverBytes = SyncKeys.all.map { other.kvs.peek($0) }
        a.probe.state = .available(fingerprint: Data(repeating: 9, count: 32))
        let writes = a.kvs.writes
        await SyncTestDevice.settle(cloud, [a, other])
        await a.deliver(KeyValueSyncChange(reason: .initialSync, keys: SyncKeys.all))  // the new account's first sync
        #expect(a.kvs.writes == writes)  // nothing pushed after the switch
        #expect(SyncKeys.all.map { other.kvs.peek($0) } == serverBytes)  // the new account's bytes are untouched
        #expect(Set(a.local.sources.map(\.name)) == ["Mine", "Theirs"])  // pull merged the cloud in
        let state = await a.store.load().state
        #expect(state.accountFingerprint == Data(repeating: 9, count: 32))
        #expect(a.engine.isPushHeld)
        // Later reads keep holding the push.
        await a.engine.refresh(local: { a.local })
        #expect(a.kvs.writes == writes)
        // The next explicit local edit lifts the hold.
        clock.advance(10)
        await a.edit { $0.preferences.favoriteTeams.append(F.team("nba", "2")) }
        #expect(a.kvs.writes > writes)
    }

    @Test func accountChangeDropsBasesAndConflictRows() async throws {
        let cloud = InMemoryCloud(), clock = ClockBox()
        let s = F.source("S")
        let a = Self.kvsDevice(cloud, F.devA, clock, local: F.snapshot(sources: [s]))
        let b = Self.kvsDevice(cloud, F.devB, clock)
        await a.start()
        cloud.deliverPending()
        await b.start()
        await SyncTestDevice.settle(cloud, [a, b])
        #expect(await a.store.load().state.bases[SyncKeys.sources] != nil)
        #expect(!a.engine.isPushHeld)
        await a.deliver(KeyValueSyncChange(reason: .accountChange, keys: []))
        let state = await a.store.load().state
        #expect(state.conflicts.isEmpty)
        #expect(a.engine.isPushHeld)
        #expect(state.bases[SyncKeys.preferences] == nil)  // old-account bases are gone, not carried over
    }

    @Test func aProbeChangeAloneIsDetectedOnTheNextEditAndHoldsThatEditsPush() async throws {
        let cloud = InMemoryCloud(), clock = ClockBox()
        let a = Self.kvsDevice(cloud, F.devA, clock, local: F.snapshot(favorites: [F.team("nba", "1")]))
        await a.start()
        a.probe.state = .available(fingerprint: Data(repeating: 4, count: 32))
        let writes = a.kvs.writes
        clock.advance(5)
        await a.edit { $0.preferences.favoriteTeams.append(F.team("nba", "2")) }
        #expect(a.kvs.writes == writes)  // detected at this edit: pull-only
        await a.deliver(KeyValueSyncChange(reason: .initialSync, keys: []))
        clock.advance(5)
        await a.edit { $0.preferences.favoriteTeams.append(F.team("nba", "3")) }
        #expect(a.kvs.writes > writes)
    }

    @Test func aQueuedPushIsFencedWhenTheAccountChangesBeforeTheWrite() async throws {
        let cloud = InMemoryCloud(), clock = ClockBox()
        let a = Self.kvsDevice(cloud, F.devA, clock, local: F.snapshot(favorites: [F.team("nba", "1")]))
        await a.start()
        a.engine.beforePushForTesting = { a.probe.state = .available(fingerprint: Data(repeating: 5, count: 32)) }
        let before = SyncKeys.all.map { a.kvs.peek($0) }
        let writes = a.kvs.writes
        clock.advance(5)
        await a.edit { $0.preferences.favoriteTeams.append(F.team("nba", "2")) }
        #expect(a.kvs.writes == writes)
        #expect(SyncKeys.all.map { a.kvs.peek($0) } == before)
    }

    // MARK: engine contract

    @Test func callsBeforeStartDoNothing() async {
        let cloud = InMemoryCloud(), clock = ClockBox()
        let a = Self.kvsDevice(cloud, F.devA, clock, local: F.snapshot(favorites: [F.team("nba", "1")]))
        let outcome = await a.engine.localChanged({ a.local })
        #expect(outcome?.isEmpty == true)
        #expect(a.kvs.calls == 0)
    }

    @Test func availabilityBecomesUpToDateWithTheSyncTime() async {
        let cloud = InMemoryCloud(), clock = ClockBox()
        let a = Self.kvsDevice(cloud, F.devA, clock, local: F.snapshot(favorites: [F.team("nba", "1")]))
        await a.start()
        #expect(a.engine.availability == .upToDate(clock.date))
    }
}
