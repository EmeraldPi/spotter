import Foundation
import SpotterModels
import Testing

@testable import CloudSync

/// Regressions for review round 4: rollback on a failed push, pins removed only for sources the merge deleted,
/// and the pre-join deletion paths (queued and snapshot-only, with and without a cloud record).
@MainActor
struct SyncEngineRound4Tests {
    typealias F = SyncFixtures

    private static let otherAccount = Data(repeating: 9, count: 32)

    /// A device that joins nothing yet: library `[s, keep]` with a pin on `s`, then deletes `s` before the
    /// initial sync arrives (the deletion is queued).
    private static func queuedDeletion(
        cloud: InMemoryCloud, clock: ClockBox
    ) async -> (SyncTestDevice, Source, Source) {
        await queuedDeletionOf(F.source("S"), F.source("Keep"), cloud: cloud, clock: clock)
    }

    /// Moves `a` to a new, empty account and lets `seeder` (its own clock) publish `library` there first.
    private static func switchAccount(
        _ a: SyncTestDevice, cloud: InMemoryCloud, seeding library: [Source], clock seederClock: ClockBox
    ) async -> SyncTestDevice {
        cloud.switchAccount()
        a.probe.state = .available(fingerprint: otherAccount)
        let seeder = SyncTestDevice(cloud: cloud, id: F.devC, clock: seederClock, local: F.snapshot(sources: library))
        await seeder.start()
        cloud.deliverPending()
        _ = a.kvs.inner.takeDeliveredChanges()  // delivered explicitly below, in order
        await a.deliver(KeyValueSyncChange(reason: .accountChange, keys: SyncKeys.all))
        await a.deliver(KeyValueSyncChange(reason: .initialSync, keys: SyncKeys.all))
        #expect(a.engine.isPushHeld)
        return seeder
    }

    // MARK: (a) rollback on a failed push

    @Test func aQuotaRejectedJoinPersistsNothingItMergedButKeepsTheStampAdvanced() async throws {
        let cloud = InMemoryCloud(), clock = ClockBox()
        let (a, _, _) = await Self.queuedDeletion(cloud: cloud, clock: clock)
        let before = await a.store.load().state
        let stampBefore = try #require(before.lastStamp)
        let documentsBefore = try SyncCoding.encode(before.documents)
        cloud.quotaExceeded = true
        clock.advance(5)
        await a.deliver(KeyValueSyncChange(reason: .initialSync, keys: []))  // the first join; its push is rejected
        let after = await a.store.load().state
        #expect(try SyncCoding.encode(after.documents) == documentsBefore)  // byte-identical to the pre-pass value
        #expect(after.documents.isEmpty)
        #expect(a.engine.documents.isEmpty)
        #expect(try #require(after.lastStamp) > stampBefore)  // the join's stamp is never reused
        #expect(after.problem == .quotaExceeded)
        #expect(a.engine.availability == .problem(.quotaExceeded))
        #expect(after.bases[SyncEngineStateKeys.pendingDeletes] != nil)  // the intent is still queued
        for key in SyncKeys.all { #expect(a.kvs.peek(key) == nil) }
    }

    @Test func aSwitchAfterAQuotaRejectedJoinLeavesTheNextAccountUnaffected() async throws {
        let cloud = InMemoryCloud(), clock = ClockBox()
        let (a, s, keep) = await Self.queuedDeletion(cloud: cloud, clock: clock)
        cloud.quotaExceeded = true
        await a.deliver(KeyValueSyncChange(reason: .initialSync, keys: []))
        cloud.quotaExceeded = false
        // The next account holds `s`, written earlier than A's deletion (an older clock): a tombstone left
        // behind by the rejected join would delete it there.
        let seeder = await Self.switchAccount(
            a, cloud: cloud, seeding: [s], clock: ClockBox(clock.date.addingTimeInterval(-1000)))
        clock.advance(5)
        await a.edit { $0.preferences.favoriteTeams.append(F.team("nba", "1")) }  // lifts the hold: A pushes
        let doc = try #require(a.sourcesDoc)
        #expect(doc.tombstones.isEmpty)
        #expect(Set(doc.sources.map(\.id)) == [s.id, keep.id])
        await SyncTestDevice.settle(cloud, [a, seeder])
        #expect(seeder.local.sources.map(\.id).contains(s.id))
    }

    /// Pinned ACCEPTED behavior (LWW by stamp): a tombstone that legitimately reached account 1 travels with this
    /// device's documents and, after the next explicit edit, deletes an older copy in account 2.
    @Test func aPushedTombstoneCrossesToTheNextAccountByStampAfterTheNextEdit() async throws {
        let cloud = InMemoryCloud(), clock = ClockBox()
        let s = F.source("S"), keep = F.source("Keep")
        let a = SyncTestDevice(cloud: cloud, id: F.devA, clock: clock, local: F.snapshot(sources: [s, keep]))
        await a.start()
        clock.advance(5)
        await a.edit {
            $0.sources.removeAll { $0.id == s.id }
            $0.deletedSources = [s.id]
        }
        #expect(try #require(a.sourcesDoc).tombstones[s.id] != nil)  // the push succeeded in account 1
        let seeder = await Self.switchAccount(
            a, cloud: cloud, seeding: [s], clock: ClockBox(clock.date.addingTimeInterval(-1000)))
        #expect(seeder.sourcesDoc?.sources.map(\.id) == [s.id])  // pull-only: account 2 is untouched so far
        clock.advance(5)
        await a.edit { $0.preferences.favoriteTeams.append(F.team("nba", "1")) }
        let doc = try #require(a.sourcesDoc)
        #expect(doc.tombstones[s.id] != nil)  // the older copy loses to the newer tombstone
        #expect(!doc.sources.map(\.id).contains(s.id))
        await SyncTestDevice.settle(cloud, [a, seeder])
        #expect(!seeder.local.sources.map(\.id).contains(s.id))
    }

    // MARK: (b) pins are tombstoned only when the merge deletes the source

    @Test func aQueuedDeleteThatLosesToANewerCloudEditKeepsTheSourceAndItsNewerPin() async throws {
        let cloud = InMemoryCloud(), clock = ClockBox()
        let s = F.source("S"), keep = F.source("Keep")
        let b = SyncTestDevice(cloud: cloud, id: F.devB, clock: clock, local: F.snapshot(sources: [s, keep]))
        await b.start()
        let (a, _, _) = await Self.queuedDeletionOf(s, keep, cloud: cloud, clock: clock)
        clock.advance(5)  // B edits and pins `s` AFTER A's queued delete
        await b.edit {
            $0.sources[0].name = "S renamed"
            $0.overrides.pin(ChannelID(sourceID: s.id, key: "y"), sourceID: s.id, networkKey: "espn")
        }
        cloud.deliverPending()
        _ = a.kvs.inner.takeDeliveredChanges()
        await a.deliver(KeyValueSyncChange(reason: .initialSync, keys: SyncKeys.all))  // first join
        let sources = try #require(a.sourcesDoc)
        #expect(sources.tombstones[s.id] == nil)
        #expect(sources.sources.first { $0.id == s.id }?.name == "S renamed")
        let overrides = try #require(a.overridesDoc)
        #expect(overrides.pins.live.keys.contains { $0.sourceID == s.id })
        #expect(overrides.pins.tombstones.isEmpty)
        #expect(a.local.overrides.pins.contains { $0.channelID == ChannelID(sourceID: s.id, key: "y") })
        await SyncTestDevice.settle(cloud, [a, b])
        #expect(b.local.overrides.pins.contains { $0.sourceID == s.id })
        #expect(a.engine.documents == b.engine.documents)
    }

    @Test func aQueuedDeleteWithNoNewerCloudEditDeletesTheSourceAndTombstonesItsPin() async throws {
        let cloud = InMemoryCloud(), clock = ClockBox()
        let s = F.source("S"), keep = F.source("Keep")
        let b = SyncTestDevice(
            cloud: cloud, id: F.devB, clock: clock, local: F.snapshot(sources: [s, keep], pins: [F.pin("espn", s.id, "y")]))
        await b.start()
        let (a, _, _) = await Self.queuedDeletionOf(s, keep, cloud: cloud, clock: clock)
        _ = a.kvs.inner.takeDeliveredChanges()
        await a.deliver(KeyValueSyncChange(reason: .initialSync, keys: SyncKeys.all))
        let sources = try #require(a.sourcesDoc)
        #expect(sources.tombstones[s.id] != nil)
        #expect(sources.sources.map(\.id) == [keep.id])
        let overrides = try #require(a.overridesDoc)
        #expect(overrides.pins.live.isEmpty)
        #expect(overrides.pins.tombstones.count == 1)
        await SyncTestDevice.settle(cloud, [a, b])
        #expect(b.local.sources.map(\.id) == [keep.id])
        #expect(b.local.overrides.pins.isEmpty)
    }

    private static func queuedDeletionOf(
        _ s: Source, _ keep: Source, cloud: InMemoryCloud, clock: ClockBox
    ) async -> (SyncTestDevice, Source, Source) {
        let a = SyncTestDevice(
            cloud: cloud, id: F.devA, clock: clock,
            local: F.snapshot(sources: [s, keep], pins: [F.pin("espn", s.id, "x")]))
        await a.start(awaitInitialSync: false)
        clock.advance(5)
        await a.edit {
            $0.sources.removeAll { $0.id == s.id }  // the pin stays behind in the snapshot, as a caller may leave it
            $0.deletedSources = [s.id]
        }
        cloud.deliverPending()  // the cloud copy reaches the cache only after the pre-join deletion was made
        return (a, s, keep)
    }

    // MARK: (c) pre-join deletion paths: queued or snapshot-only, no key or a key without the record

    enum DeletionPath: String, CaseIterable, Sendable { case queued, snapshotOnly }

    @Test(arguments: DeletionPath.allCases, [false, true])
    func aPreJoinDeletionTombstonesTheSourceAndItsPinOnEveryPath(path: DeletionPath, cloudHasSourcesKey: Bool) async throws {
        let cloud = InMemoryCloud(), clock = ClockBox()
        let s = F.source("S"), keep = F.source("Keep")
        if cloudHasSourcesKey {  // the key exists, but never held `s`
            let other = SyncTestDevice(cloud: cloud, id: F.devB, clock: clock, local: F.snapshot(sources: [F.source("Other")]))
            await other.start()
        }
        let a: SyncTestDevice
        switch path {
        case .queued:
            (a, _, _) = await Self.queuedDeletionOf(s, keep, cloud: cloud, clock: clock)
            #expect(await a.store.load().state.bases[SyncEngineStateKeys.pendingDeletes] != nil)
        case .snapshotOnly:
            // `s` was never in a snapshot the engine saw: the only report is `deletedSources` in the join call.
            a = SyncTestDevice(
                cloud: cloud, id: F.devA, clock: clock, local: F.snapshot(sources: [keep], pins: [F.pin("espn", s.id, "x")]))
            await a.start(awaitInitialSync: false)
            #expect(await a.store.load().state.bases[SyncEngineStateKeys.pendingDeletes] == nil)
            a.local.deletedSources = [s.id]
            cloud.deliverPending()
        }
        _ = a.kvs.inner.takeDeliveredChanges()
        clock.advance(5)
        await a.deliver(KeyValueSyncChange(reason: .initialSync, keys: SyncKeys.all))  // first join
        let label = "\(path) key=\(cloudHasSourcesKey)"
        let sources = try #require(a.sourcesDoc)
        #expect(sources.tombstones[s.id] != nil, "\(label)")
        #expect(!sources.sources.map(\.id).contains(s.id), "\(label)")
        let overrides = try #require(a.overridesDoc)
        #expect(overrides.pins.live.isEmpty, "\(label)")
        #expect(overrides.pins.tombstones.count == 1, "\(label)")
        // A device holding `s` from an older view cannot bring it back.
        let late = SyncTestDevice(
            cloud: cloud, id: F.devC, clock: ClockBox(clock.date.addingTimeInterval(-1000)), local: F.snapshot(sources: [s]))
        cloud.deliverPending()
        await late.start()
        await SyncTestDevice.settle(cloud, [a, late])
        #expect(!late.local.sources.map(\.id).contains(s.id), "\(label)")
    }
}
