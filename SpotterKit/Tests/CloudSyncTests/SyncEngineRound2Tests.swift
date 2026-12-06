import Foundation
import SpotterModels
import Testing

@testable import CloudSync

/// Regressions for review round 2: readiness gate, pre-join deletions, outcome generations, blind races.
@MainActor
struct SyncEngineRound2Tests {
    typealias F = SyncFixtures

    private static func populatedCloud() async -> (InMemoryCloud, ClockBox, SyncTestDevice) {
        let cloud = InMemoryCloud(), clock = ClockBox()
        let b = SyncTestDevice(
            cloud: cloud, id: F.devB, clock: clock, local: F.snapshot(favorites: [F.team("nba", "9")], sources: [F.source("Theirs")]))
        await b.start()
        return (cloud, clock, b)
    }

    // MARK: 1. The gate opens on cloud contact (cached content, a signal, or the settle wake)

    @Test func aCachedValueOpensTheGateAndJoinsWithoutClobbering() async throws {
        let cloud = InMemoryCloud(), clock = ClockBox()
        let b = SyncTestDevice(
            cloud: cloud, id: F.devB, clock: clock,
            local: F.snapshot(favorites: [F.team("nba", "9")], sources: [F.source("Theirs")], appearance: .dark))
        await b.start()
        let a = SyncTestDevice(cloud: cloud, id: F.devA, clock: clock, local: F.snapshot(sources: [F.source("Mine")]))
        cloud.deliverPending()  // A's store now holds B's values; A has not processed any event
        #expect(a.kvs.peek(SyncKeys.sources) != nil)
        let theirsRecord = try #require(b.sourcesDoc).records.values.first { $0.name.value == "Theirs" }
        await a.start(awaitInitialSync: false)
        #expect(!a.engine.isAwaitingCloudContact)
        #expect(a.engine.cloudContact == .cachedContent)
        #expect(a.kvs.writes > 0)
        // It joined: B's records, favorites and appearance survive, A's additions are unioned.
        #expect(Set(a.local.sources.map(\.name)) == ["Mine", "Theirs"])
        #expect(a.local.preferences.appearance == .dark)
        #expect(a.local.preferences.favoriteTeams.map(\.key.teamID) == ["9"])
        let after = try #require(a.sourcesDoc)
        #expect(after.records.values.first { $0.name.value == "Theirs" } == theirsRecord)  // not replaced by a seed
        #expect(try #require(a.prefsDoc).appearance.stamp == b.prefsDoc?.appearance.stamp)
    }

    @Test func serverChangeOpensTheGateButQuotaDoesNot() async {
        let (cloud, clock, _) = await Self.populatedCloud()
        let a = SyncTestDevice(cloud: cloud, id: F.devA, clock: clock, local: F.snapshot(sources: [F.source("Mine")]))
        await a.start(awaitInitialSync: false)
        cloud.deliverPending()  // the values reach A's cache after the start, with no event processed
        await a.deliver(KeyValueSyncChange(reason: .quotaViolation, keys: SyncKeys.all))
        #expect(a.kvs.writes == 0)
        #expect(a.engine.isAwaitingCloudContact)
        await a.deliver(KeyValueSyncChange(reason: .serverChange, keys: SyncKeys.all))
        #expect(!a.engine.isAwaitingCloudContact)
        #expect(a.engine.cloudContact == .signal)
        #expect(a.kvs.writes > 0)
    }

    @Test func anAccountSwitchStartsANewEpochAndTheAccountChangeIsContact() async {
        let (cloud, clock, _) = await Self.populatedCloud()
        let a = SyncTestDevice(cloud: cloud, id: F.devA, clock: clock, local: F.snapshot(favorites: [F.team("nba", "1")]))
        cloud.deliverPending()
        await a.start()
        #expect(!a.engine.isAwaitingCloudContact)
        let epoch = a.engine.contactEpoch
        let writes = a.kvs.writes
        await a.deliver(KeyValueSyncChange(reason: .accountChange, keys: []))
        #expect(a.engine.contactEpoch > epoch)
        #expect(!a.engine.isAwaitingCloudContact)  // the event itself is contact
        #expect(a.engine.cloudContact == .signal)
        #expect(a.engine.isPushHeld)
        #expect(a.kvs.writes == writes)  // pull-only
        clock.advance(5)
        await a.edit { $0.preferences.favoriteTeams.append(F.team("nba", "2")) }
        #expect(!a.engine.isPushHeld)
        #expect(a.kvs.writes > writes)
    }

    @Test func aProbeOnlySwitchReturnsAtTheClosedGateDespiteCachedBytes() async {
        let (cloud, clock, _) = await Self.populatedCloud()
        let a = SyncTestDevice(cloud: cloud, id: F.devA, clock: clock, local: F.snapshot(favorites: [F.team("nba", "1")]))
        cloud.deliverPending()
        await a.start()
        #expect(!a.engine.isAwaitingCloudContact)
        let writes = a.kvs.writes
        a.probe.state = .available(fingerprint: Data(repeating: 4, count: 32))  // switched, no event
        await a.engine.refresh(local: { a.local })
        #expect(a.engine.isAwaitingCloudContact)  // the cache is untrusted after a switch
        #expect(a.engine.isPushHeld)
        #expect(a.kvs.writes == writes)
        clock.advance(5)
        await a.edit { $0.preferences.favoriteTeams.append(F.team("nba", "2")) }
        #expect(a.kvs.writes == writes)  // still closed: no signal, no settle
        await a.deliver(KeyValueSyncChange(reason: .initialSync, keys: []))
        #expect(!a.engine.isAwaitingCloudContact)
    }

    // MARK: 2. Deletions made before the first join

    @Test func aDeletionMadeBeforeTheFirstJoinKeepsTheSourceAndItsPinDeleted() async throws {
        let cloud = InMemoryCloud(), clock = ClockBox()
        let s = F.source("S"), keep = F.source("Keep")
        let b = SyncTestDevice(
            cloud: cloud, id: F.devB, clock: clock, local: F.snapshot(sources: [s, keep], pins: [F.pin("espn", s.id, "x")]))
        await b.start()
        // A: fresh state, the same library locally (never synced), cloud populated but not yet read.
        let a = SyncTestDevice(
            cloud: cloud, id: F.devA, clock: clock, local: F.snapshot(sources: [s, keep], pins: [F.pin("espn", s.id, "x")]))
        await a.start(awaitInitialSync: false)
        clock.advance(5)
        await a.edit {
            $0.sources.removeAll { $0.id == s.id }  // the pin is left behind in the snapshot, as a caller may
            $0.deletedSources = [s.id]
        }
        #expect(a.kvs.writes == 0)  // still waiting for the initial sync
        cloud.deliverPending()  // the cloud copy reaches the cache only after the pre-join deletion was made
        await a.deliver(KeyValueSyncChange(reason: .initialSync, keys: SyncKeys.all))  // first join
        let sources = try #require(a.sourcesDoc)
        #expect(sources.tombstones[s.id] != nil)
        #expect(sources.sources.map(\.id) == [keep.id])
        let overrides = try #require(a.overridesDoc)
        #expect(overrides.pins.live.isEmpty)
        #expect(overrides.pins.tombstones.count == 1)
        #expect(a.local.sources.map(\.id) == [keep.id])
        #expect(a.local.overrides.pins.isEmpty)
        await SyncTestDevice.settle(cloud, [a, b])
        #expect(b.local.sources.map(\.id) == [keep.id])
        #expect(b.local.overrides.pins.isEmpty)
        #expect(a.engine.documents == b.engine.documents)
    }

    // MARK: 3. Outcomes are stamped with the START generation; a mid-pass switch yields nil

    @Test func anAccountSwitchInsideAPassYieldsNoOutcomeAndNeverReplaysOldAccountNews() async throws {
        let cloud = InMemoryCloud(), clock = ClockBox()
        let s = F.source("S")
        let a = SyncTestDevice(cloud: cloud, id: F.devA, clock: clock, local: F.snapshot(sources: [s]))
        let b = SyncTestDevice(cloud: cloud, id: F.devB, clock: clock)
        await a.start()
        cloud.deliverPending()
        await b.start()
        await SyncTestDevice.settle(cloud, [a, b])
        clock.advance(5)
        await b.edit {
            $0.sources.removeAll()
            $0.deletedSources = [s.id]
        }
        cloud.deliverPending()  // B's deletion is readable by A, notification still queued
        let started = a.engine.generation
        // The account moves while A's pass is about to push: the new account's cloud is empty.
        a.engine.beforePushForTesting = {
            cloud.switchAccount()
            a.probe.state = .available(fingerprint: Data(repeating: 7, count: 32))
        }
        a.local.preferences.favoriteTeams.append(F.team("nba", "1"))  // something to push, so the fence is reached
        clock.advance(5)
        let outcome = await a.engine.localChanged({ a.local })
        #expect(outcome == nil)  // nothing from the old account's pass may be applied
        #expect(a.engine.generation > started)
        #expect(a.local.sources.map(\.id) == [s.id])  // the old account's deletion was NOT delivered
        if case .upToDate = a.engine.availability { Issue.record("a fenced pass must not be upToDate") }
        // After the new account's initial sync the old account's deletion is gone for good, not replayed.
        a.engine.beforePushForTesting = nil
        let retried = try #require(await a.engine.remoteChanged(KeyValueSyncChange(reason: .initialSync, keys: []), local: { a.local }))
        #expect(retried.sourceEffects.deleted.isEmpty)
        #expect(a.local.sources.map(\.id) == [s.id])
        #expect(retried.generation == a.engine.generation)
        // A post-switch local edit emits normally (and lifts the hold).
        let writes = a.kvs.writes
        clock.advance(5)
        let edit = try #require(await a.engine.localChanged({
            var snapshot = a.local
            snapshot.sources.append(F.source("New"))
            return snapshot
        }))
        #expect(edit.generation == a.engine.generation)
        #expect(a.kvs.writes > writes)
    }

    // MARK: 4. Blind-blind races converge by newer-wins with no rows (accepted behavior)

    @Test func blindRenamesConvergeOnTheNewerStampWithZeroRowsInEitherOrder() async throws {
        for aFirst in [true, false] {
            let cloud = InMemoryCloud(), clock = ClockBox()
            let base = clock.date
            let s = F.source("Original")
            let a = SyncTestDevice(cloud: cloud, id: F.devA, clock: clock, local: F.snapshot(sources: [s]))
            let b = SyncTestDevice(cloud: cloud, id: F.devB, clock: clock)
            await a.start()
            cloud.deliverPending()
            await b.start()
            await SyncTestDevice.settle(cloud, [a, b])
            // A's edit is stamped at base+10, B's at base+5; neither device reads the other's push before its own.
            func editA() async {
                clock.date = base.addingTimeInterval(10)
                await a.edit { $0.sources[0].name = "From A" }
            }
            func editB() async {
                clock.date = base.addingTimeInterval(5)
                await b.edit { $0.sources[0].name = "From B" }
            }
            if aFirst { await editA(); await editB() } else { await editB(); await editA() }
            await SyncTestDevice.settle(cloud, [a, b])
            #expect(a.local.sources[0].name == "From A", "aFirst=\(aFirst)")  // the @10 edit wins
            #expect(b.local.sources[0].name == "From A", "aFirst=\(aFirst)")
            #expect(a.engine.conflicts.isEmpty && b.engine.conflicts.isEmpty, "aFirst=\(aFirst)")
            for key in SyncKeys.all { #expect(a.kvs.peek(key) == b.kvs.peek(key)) }
            #expect(a.local == b.local)
            #expect(a.engine.documents == b.engine.documents)
        }
    }
}
