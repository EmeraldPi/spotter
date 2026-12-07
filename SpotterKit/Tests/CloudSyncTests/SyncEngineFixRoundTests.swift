import Foundation
import SpotterModels
import Testing

@testable import CloudSync

/// Regressions for review round 1 (startup gate, durable stamps, partial quota, account fence, pin hygiene,
/// snapshot providers, conflict rows).
@MainActor
struct SyncEngineFixRoundTests {
    typealias F = SyncFixtures

    private static func newest(_ data: Data?, as key: String) -> SyncStamp? {
        guard let data else { return nil }
        switch key {
        case SyncKeys.preferences:
            guard case .readable(let e) = SyncEnvelope<PreferencesSyncDocument>.read(data) else { return nil }
            return SyncStampScan.stamps(in: e.body).max()
        default: return nil
        }
    }

    // MARK: Critical: startup must not overwrite the cloud

    @Test func startOnAPopulatedAccountBeforeDeliveryWritesNothingThenMergesAfterDelivery() async throws {
        let cloud = InMemoryCloud(), clock = ClockBox()
        let b = SyncTestDevice(
            cloud: cloud, id: F.devB, clock: clock,
            local: F.snapshot(favorites: [F.team("nba", "9")], sources: [F.source("Theirs")], appearance: .dark))
        await b.start()
        let a = SyncTestDevice(
            cloud: cloud, id: F.devA, clock: clock,
            local: F.snapshot(favorites: [F.team("nba", "1")], sources: [F.source("Mine")]))
        let before = SyncKeys.all.map { b.kvs.peek($0) }
        let outcome = await a.start(awaitInitialSync: false)  // the cloud copy has not been delivered yet
        #expect(outcome.isEmpty)
        #expect(a.kvs.writes == 0)
        #expect(a.engine.isAwaitingCloudContact)
        #expect(a.engine.availability != .upToDate(clock.date))
        // Even a local edit does not seed or push while the cloud is unknown.
        clock.advance(1)
        await a.edit { $0.preferences.favoriteTeams.append(F.team("nba", "2")) }
        #expect(a.kvs.writes == 0)
        #expect(SyncKeys.all.map { b.kvs.peek($0) } == before)
        // After delivery it joins, merges and pushes.
        cloud.deliverPending()
        await a.drain()
        #expect(a.kvs.writes > 0)
        #expect(a.local.preferences.appearance == .dark)  // the cloud's value, not A's default
        #expect(Set(a.local.sources.map(\.name)) == ["Mine", "Theirs"])
        await SyncTestDevice.settle(cloud, [a, b])
        #expect(Set(b.local.preferences.favoriteTeams.map(\.key.teamID)) == ["1", "2", "9"])
    }

    @Test func aGenuinelyEmptyAccountProceedsOnceInitialSyncIsObserved() async {
        let cloud = InMemoryCloud(), clock = ClockBox()
        let a = SyncTestDevice(cloud: cloud, id: F.devA, clock: clock, local: F.snapshot(favorites: [F.team("nba", "1")]))
        await a.start(awaitInitialSync: false)
        #expect(a.kvs.writes == 0)
        await a.deliver(KeyValueSyncChange(reason: .initialSync, keys: []))
        #expect(a.kvs.writes > 0)
        #expect(a.prefsDoc?.preferences.favoriteTeams.count == 1)
    }

    @Test func anUnavailableAccountNeverTouchesTheStoreEvenAfterAnInitialSync() async {
        let cloud = InMemoryCloud(), clock = ClockBox()
        let a = SyncTestDevice(
            cloud: cloud, id: F.devA, clock: clock, local: F.snapshot(favorites: [F.team("nba", "1")]), account: .unavailable)
        await a.start()
        await a.deliver(KeyValueSyncChange(reason: .initialSync, keys: []))
        #expect(a.kvs.calls == 0)
    }

    // MARK: Important 1: durable stamps

    @Test func aStampIsDurableBeforeAnyPushOrderingObserved() async throws {
        let cloud = InMemoryCloud(), clock = ClockBox()
        let a = SyncTestDevice(cloud: cloud, id: F.devA, clock: clock, local: F.snapshot(favorites: [F.team("nba", "1")]))
        await a.start()
        clock.advance(10)
        var onDiskAtPush: (millis: Int64, counter: Int)?
        let file = a.file
        a.engine.beforePushForTesting = {
            let raw = try? JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any]
            if let stamp = raw?["lastStamp"] as? [String: Any], let m = stamp["millis"] as? Int64, let c = stamp["counter"] as? Int {
                onDiskAtPush = (m, c)
            }
        }
        await a.edit { $0.preferences.favoriteTeams.append(F.team("nba", "2")) }
        let pushed = try #require(Self.newest(a.kvs.peek(SyncKeys.preferences), as: SyncKeys.preferences))
        let disk = try #require(onDiskAtPush)  // the hook ran: a push really happened
        #expect(disk.millis > pushed.millis || (disk.millis == pushed.millis && disk.counter >= Int(pushed.counter)))
    }

    @Test func aStateSaveThatFailsStopsThePushAndSurfacesNonUpToDate() async throws {
        let cloud = InMemoryCloud(), clock = ClockBox()
        let a = SyncTestDevice(cloud: cloud, id: F.devA, clock: clock, local: F.snapshot(favorites: [F.team("nba", "1")]))
        await a.start()
        let before = SyncKeys.all.map { a.kvs.peek($0) }
        let writes = a.kvs.writes
        let dir = a.file.deletingLastPathComponent()
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: dir.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: dir.path) }
        var pushAttempted = false
        a.engine.beforePushForTesting = { pushAttempted = true }
        clock.advance(10)
        await a.edit { $0.preferences.favoriteTeams.append(F.team("nba", "2")) }
        #expect(!pushAttempted)  // ordering: the failed save came first, so no push was even attempted
        #expect(a.kvs.writes == writes)
        #expect(SyncKeys.all.map { a.kvs.peek($0) } == before)
        #expect(a.engine.availability == .unavailable)
        // Once saving works again the same edit goes out.
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: dir.path)
        await a.engine.refresh(local: { a.local })
        #expect(a.kvs.writes > writes)
        #expect(a.prefsDoc?.preferences.favoriteTeams.count == 2)
    }

    @Test func aRestartResumesAboveStampsItObservedButNeverIssued() async throws {
        let cloud = InMemoryCloud()
        let clockA = ClockBox(Date(timeIntervalSince1970: 1_800_000_000))
        let clockB = ClockBox(Date(timeIntervalSince1970: 1_800_100_000))  // B's clock runs far ahead
        let a = SyncTestDevice(cloud: cloud, id: F.devA, clock: clockA, local: F.snapshot(favorites: [F.team("nba", "1")]))
        let b = SyncTestDevice(cloud: cloud, id: F.devB, clock: clockB)
        await a.start()
        cloud.deliverPending()
        await b.start()
        clockB.advance(10)
        await b.edit { $0.preferences.favoriteTeams.append(F.team("nba", "2")) }
        cloud.deliverPending()
        await a.drain()  // A observes B's far-future stamps; A itself issues nothing
        let observed = try #require(Self.newest(b.kvs.peek(SyncKeys.preferences), as: SyncKeys.preferences))
        a.probe.state = .unavailable  // the restarted process cannot read the cloud: only its own files remember B's stamps
        let restarted = a.restarted()
        await restarted.start()
        await restarted.edit { $0.preferences.favoriteTeams.append(F.team("nba", "3")) }  // A's clock is still far behind
        let issued = try #require(await restarted.store.load().state.lastStamp)
        #expect(issued > observed)
    }

    // MARK: Important 2: partial quota rejection

    @Test func aBatchThatIsPartlyRejectedRestoresTheKeysItAlreadyWrote() async throws {
        let cloud = InMemoryCloud(), clock = ClockBox()
        let a = SyncTestDevice(
            cloud: cloud, id: F.devA, clock: clock, local: F.snapshot(favorites: [F.team("nba", "1")], sources: [F.source("S")]))
        await a.start()
        let before = SyncKeys.all.map { a.kvs.peek($0) }
        #expect(before.compactMap { $0 }.count >= 2)
        a.kvs.rejecting = [SyncKeys.sources]  // the first key (preferences) is accepted, the second rejected
        clock.advance(10)
        await a.edit {
            $0.preferences.favoriteTeams.append(F.team("nba", "2"))
            $0.sources.append(F.source("Another"))
        }
        #expect(SyncKeys.all.map { a.kvs.peek($0) } == before)  // preferences was put back
        #expect(a.engine.availability == .problem(.quotaExceeded))
        a.kvs.rejecting = []
        await a.engine.refresh(local: { a.local })
        #expect(a.sourcesDoc?.sources.count == 2)
        if case .upToDate = a.engine.availability {} else { Issue.record("expected recovery, got \(a.engine.availability)") }
    }

    // MARK: Important 3: account fence

    @Test func aFenceHitCompletesTheSwitchInsteadOfSucceedingSilently() async throws {
        let cloud = InMemoryCloud(), clock = ClockBox()
        let a = SyncTestDevice(cloud: cloud, id: F.devA, clock: clock, local: F.snapshot(favorites: [F.team("nba", "1")]))
        await a.start()
        let newFingerprint = Data(repeating: 5, count: 32)
        a.engine.beforePushForTesting = { a.probe.state = .available(fingerprint: newFingerprint) }
        let writes = a.kvs.writes
        clock.advance(10)
        await a.edit { $0.preferences.favoriteTeams.append(F.team("nba", "2")) }
        #expect(a.kvs.writes == writes)
        #expect(a.engine.isPushHeld)
        #expect(await a.store.load().state.accountFingerprint == newFingerprint)
        if case .upToDate = a.engine.availability { Issue.record("fenced pass must not report upToDate") }
        // And it stays pull-only until the next explicit edit.
        a.engine.beforePushForTesting = nil
        await a.engine.refresh(local: { a.local })
        #expect(a.kvs.writes == writes)
        #expect(a.engine.isAwaitingCloudContact)  // the new account has not been read yet
        await a.deliver(KeyValueSyncChange(reason: .initialSync, keys: []))
        #expect(a.kvs.writes == writes)  // still pull-only
        clock.advance(10)
        await a.edit { $0.preferences.favoriteTeams.append(F.team("nba", "3")) }
        #expect(a.kvs.writes > writes)
    }

    @Test func anAccountSwitchSeenWhileDisabledInstallsTheHoldAtReEnableEvenIfFingerprintsMatch() async throws {
        let cloud = InMemoryCloud(), clock = ClockBox()
        let a = SyncTestDevice(cloud: cloud, id: F.devA, clock: clock, local: F.snapshot(favorites: [F.team("nba", "1")]))
        await a.start()
        _ = try await a.engine.setEnabled(false, local: { a.local })
        await a.deliver(KeyValueSyncChange(reason: .accountChange, keys: []))  // the account moved while off...
        // ...and the probe reads the original account again by the time sync is turned back on.
        clock.advance(10)
        await a.edit { $0.preferences.favoriteTeams.append(F.team("nba", "2")) }
        let writes = a.kvs.writes
        let outcome = try await a.engine.setEnabled(true, local: { a.local })
        a.apply(outcome)
        #expect(a.engine.isPushHeld)
        #expect(a.kvs.writes == writes)  // pull-only after re-enable
        await a.deliver(KeyValueSyncChange(reason: .initialSync, keys: []))
        #expect(a.kvs.writes == writes)
        clock.advance(10)
        await a.edit { $0.preferences.favoriteTeams.append(F.team("nba", "3")) }
        #expect(a.kvs.writes > writes)  // the next explicit edit lifts it
    }

    // MARK: Important 4: pin hygiene with a local deletion

    @Test func aPinArrivingAfterALocalDeletionIsTombstonedNotLeftLive() async throws {
        let cloud = InMemoryCloud(), clock = ClockBox()
        let s = F.source("S"), keep = F.source("Keep")
        let a = SyncTestDevice(cloud: cloud, id: F.devA, clock: clock, local: F.snapshot(sources: [s, keep]))
        let b = SyncTestDevice(cloud: cloud, id: F.devB, clock: clock)
        await a.start()
        cloud.deliverPending()
        await b.start()
        await SyncTestDevice.settle(cloud, [a, b])
        clock.advance(5)
        await b.edit { $0.overrides.pin(ChannelID(sourceID: s.id, key: "x"), sourceID: s.id, networkKey: "espn") }
        clock.advance(5)
        // A deletes the source before B's pin reaches it.
        await a.edit {
            $0.sources.removeAll { $0.id == s.id }
            $0.deletedSources = [s.id]
        }
        cloud.deliverPending()
        await a.drain()  // only A reacts: B's own hygiene cannot mask A's
        #expect(a.local.overrides.pins.isEmpty)
        #expect(try #require(a.overridesDoc).pins.live.isEmpty)
        #expect(try #require(a.overridesDoc).pins.tombstones.count == 1)
        await SyncTestDevice.settle(cloud, [a, b])
        for d in [a, b] {
            #expect(d.local.overrides.pins.isEmpty)
            #expect(d.local.sources.map(\.id) == [keep.id])
        }
        #expect(a.engine.documents == b.engine.documents)
    }

    // MARK: Important 5: providers and generations

    @Test func aQueuedCallEvaluatesItsSnapshotUnderTheGateAndSoNeverDeletesWhatAPullJustAdded() async throws {
        let cloud = InMemoryCloud(), clock = ClockBox()
        let s1 = F.source("S1"), added = F.source("Added")
        let a = SyncTestDevice(cloud: cloud, id: F.devA, clock: clock, local: F.snapshot(sources: [s1]))
        let b = SyncTestDevice(cloud: cloud, id: F.devB, clock: clock)
        await a.start()
        cloud.deliverPending()
        await b.start()
        await SyncTestDevice.settle(cloud, [a, b])
        clock.advance(5)
        await b.edit { $0.sources.append(added) }
        cloud.deliverPending()
        var log: [String] = []
        // Deterministic hand-off through instrumented gate seams (signals, no yields, no timing): the pull takes
        // the gate and is HELD there until the test lets it go; the second call is queued only after that is
        // observed, and the pull is released only after the engine reports the second call parked.
        let pullHolds = SyncTestSignal(), letPullGo = SyncTestSignal(), queuedParked = SyncTestSignal()
        var acquisitions = 0
        a.engine.gateAcquiredForTesting = {
            acquisitions += 1
            log.append("acquired \(acquisitions)")
            guard acquisitions == 1 else { return }
            pullHolds.fire()
            await letPullGo.wait()
        }
        a.engine.gateParkedForTesting = {
            log.append("parked")
            queuedParked.fire()
        }
        a.engine.gateReleasedForTesting = { log.append("released") }
        let changes = a.kvs.inner.takeDeliveredChanges()
        let change = try #require(changes.count == 1 ? changes.first : nil)  // the pull is exactly one pass
        let pull = Task { await a.deliver(change) }
        await pullHolds.wait()
        #expect(a.engine.isGateHeld)
        let queued = Task { () -> SyncEngineOutcome? in
            await a.engine.localChanged({
                log.append(a.local.sources.contains { $0.id == added.id } ? "provider sees pulled source" : "provider stale")
                return a.local
            })
        }
        await queuedParked.wait()
        #expect(a.engine.waitingOperations == 1)  // proof: the second call is parked at the gate...
        #expect(log == ["acquired 1", "parked"])  // ...has not evaluated its provider, and the pull still holds
        letPullGo.fire()
        _ = await pull.value
        let outcome = try #require(await queued.value)
        a.engine.gateReleasedForTesting = nil
        a.engine.gateAcquiredForTesting = nil
        a.engine.gateParkedForTesting = nil
        #expect(log == ["acquired 1", "parked", "released", "acquired 2", "provider sees pulled source", "released"])
        #expect(outcome.sourceEffects.deleted.isEmpty)
        let doc = try #require(a.sourcesDoc)
        #expect(Set(doc.sources.map(\.id)) == [s1.id, added.id])
        #expect(doc.tombstones.isEmpty)
    }

    @Test func outcomesCarryTheEngineGenerationAndAnAccountSwitchMakesThemStale() async throws {
        let cloud = InMemoryCloud(), clock = ClockBox()
        let a = SyncTestDevice(cloud: cloud, id: F.devA, clock: clock, local: F.snapshot(favorites: [F.team("nba", "1")]))
        let outcome = await a.start()
        #expect(outcome.generation == a.engine.generation)
        let first = a.engine.generation
        clock.advance(2)
        let edit = await a.edit { $0.preferences.favoriteTeams.append(F.team("nba", "2")) }
        #expect(edit.generation == first)  // ordinary passes stay in the same epoch
        await a.deliver(KeyValueSyncChange(reason: .accountChange, keys: []))
        #expect(a.engine.generation > first)
        #expect(edit.generation != a.engine.generation)  // an applier must now discard `edit`
    }

    // MARK: Important 6 + Minor: conflict rows

    private static func pair() -> (cloud: InMemoryCloud, clock: ClockBox, a: SyncTestDevice, b: SyncTestDevice) {
        let cloud = InMemoryCloud(), clock = ClockBox()
        let s = F.source("Original")
        return (
            cloud, clock, SyncTestDevice(cloud: cloud, id: F.devA, clock: clock, local: F.snapshot(sources: [s])),
            SyncTestDevice(cloud: cloud, id: F.devB, clock: clock)
        )
    }

    private static func startBoth(_ p: (cloud: InMemoryCloud, clock: ClockBox, a: SyncTestDevice, b: SyncTestDevice)) async {
        await p.a.start()
        p.cloud.deliverPending()
        await p.b.start()
        await SyncTestDevice.settle(p.cloud, [p.a, p.b])
    }

    @Test func concurrentRenamesRaiseExactlyOneRowInEitherWriteOrderWithNoRepublishLoop() async throws {
        var rows: [[SyncConflict]] = []
        for aFirst in [true, false] {
            let p = Self.pair()
            await Self.startBoth(p)
            let (one, two) = aFirst ? (p.a, p.b) : (p.b, p.a)
            p.clock.advance(1)
            await one.edit { $0.sources[0].name = "First" }
            p.cloud.deliverPending()  // the first push is in the second device's store, its event still queued
            p.clock.advance(1)
            await two.edit { $0.sources[0].name = "Second" }
            await SyncTestDevice.settle(p.cloud, [p.a, p.b])
            let all = p.a.engine.conflicts + p.b.engine.conflicts
            #expect(all.count == 1, "write order aFirst=\(aFirst)")
            #expect(all.first?.kept == "Second" && all.first?.other == "First")
            #expect(p.a.local.sources[0].name == "Second" && p.b.local.sources[0].name == "Second")
            #expect(p.a.engine.documents == p.b.engine.documents)
            rows.append(all)
            // No republish loop: another full settle changes neither bytes nor write counts.
            let bytes = SyncKeys.all.map { p.a.kvs.peek($0) }
            let writes = (p.a.kvs.writes, p.b.kvs.writes)
            await p.a.engine.refresh(local: { p.a.local })
            await p.b.engine.refresh(local: { p.b.local })
            await SyncTestDevice.settle(p.cloud, [p.a, p.b])
            #expect(SyncKeys.all.map { p.a.kvs.peek($0) } == bytes)
            #expect((p.a.kvs.writes, p.b.kvs.writes) == writes)
            #expect((p.a.engine.conflicts + p.b.engine.conflicts).count == 1)
        }
        // Identical content whichever side wrote first.
        #expect(rows[0].map { [$0.field.rawValue, $0.kept, $0.other] } == rows[1].map { [$0.field.rawValue, $0.kept, $0.other] })
    }

    @Test func aRepeatedDetectionUpdatesTheOneRowInPlace() async throws {
        let p = Self.pair()
        await Self.startBoth(p)
        p.clock.advance(1)
        await p.a.edit { $0.sources[0].name = "First" }
        p.cloud.deliverPending()
        p.clock.advance(1)
        await p.b.edit { $0.sources[0].name = "Second" }
        let row = try #require(p.b.engine.conflicts.first)
        // The same source+field conflicts again with new values: still exactly one row, updated.
        p.clock.advance(1)
        await p.a.edit { $0.sources[0].name = "Third" }
        p.cloud.deliverPending()
        p.clock.advance(1)
        await p.b.edit { $0.sources[0].name = "Fourth" }
        let rowsB = p.b.engine.conflicts.filter { $0.sourceID == row.sourceID && $0.field == .name }
        #expect(rowsB.count == 1)
        #expect(rowsB.first?.kept == "Fourth")
    }

    @Test func aSequentialChainRaisesNoRowAndAdoptsTheLaterEdit() async throws {
        let p = Self.pair()
        await Self.startBoth(p)
        p.clock.advance(1)
        await p.a.edit { $0.sources[0].name = "From A" }
        await SyncTestDevice.settle(p.cloud, [p.a, p.b])  // B receives A's value...
        #expect(p.b.local.sources[0].name == "From A")
        p.clock.advance(1)
        await p.b.edit { $0.sources[0].name = "From B" }  // ...and builds on it
        await SyncTestDevice.settle(p.cloud, [p.a, p.b])
        #expect(p.a.engine.conflicts.isEmpty && p.b.engine.conflicts.isEmpty)
        #expect(p.a.local.sources[0].name == "From B")
        #expect(p.b.local.sources[0].name == "From B")
    }
}
