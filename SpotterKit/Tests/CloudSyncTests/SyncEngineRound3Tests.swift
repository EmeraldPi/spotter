import Foundation
import SpotterModels
import Testing

@testable import CloudSync

/// Regressions for review round 3: account-first ordering, join tombstone seeding, closed-gate persistence.
@MainActor
struct SyncEngineRound3Tests {
    typealias F = SyncFixtures

    // MARK: (a) account first, then the readiness event

    @Test func anInitialSyncRevealingANewFingerprintOpensTheGateOnThatEvent() async {
        let cloud = InMemoryCloud(), clock = ClockBox()
        let a = SyncTestDevice(cloud: cloud, id: F.devA, clock: clock, local: F.snapshot(favorites: [F.team("nba", "1")]))
        await a.start()
        #expect(!a.engine.isAwaitingCloudContact)
        a.probe.state = .available(fingerprint: Data(repeating: 6, count: 32))  // the account changed, no accountChange event
        let writes = a.kvs.writes
        let generation = a.engine.generation
        await a.deliver(KeyValueSyncChange(reason: .initialSync, keys: []))
        #expect(!a.engine.isAwaitingCloudContact)  // this very event opened it, under the new account
        #expect(a.engine.isPushHeld)  // and the switch was applied: pull-only
        #expect(a.kvs.writes == writes)
        #expect(a.engine.generation > generation)
        // A repeat under the same fingerprint changes nothing.
        let settled = a.engine.generation
        await a.deliver(KeyValueSyncChange(reason: .initialSync, keys: []))
        #expect(!a.engine.isAwaitingCloudContact)
        #expect(a.engine.generation == settled)
        #expect(a.kvs.writes == writes)
    }

    // MARK: (b) deletions before the first join, with and without a cloud record

    private static func deleteBeforeJoin(
        cloudHasSourcesKey: Bool
    ) async throws -> (SyncTestDevice, InMemoryCloud, ClockBox, Source) {
        let cloud = InMemoryCloud(), clock = ClockBox()
        let s = F.source("S"), keep = F.source("Keep")
        if cloudHasSourcesKey {
            let other = SyncTestDevice(cloud: cloud, id: F.devB, clock: clock, local: F.snapshot(sources: [F.source("Other")]))
            await other.start()
        }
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
        return (a, cloud, clock, s)
    }

    @Test(arguments: [false, true])
    func aDeletionWithNoCloudRecordStillTombstonesTheSourceAndItsPinsAcrossTheJoin(cloudHasSourcesKey: Bool) async throws {
        let (a, cloud, _, s) = try await Self.deleteBeforeJoin(cloudHasSourcesKey: cloudHasSourcesKey)
        await a.deliver(KeyValueSyncChange(reason: .initialSync, keys: SyncKeys.all))  // first join
        let sources = try #require(a.sourcesDoc)
        #expect(sources.tombstones[s.id] != nil, "key present: \(cloudHasSourcesKey)")
        #expect(!sources.sources.map(\.id).contains(s.id))
        let overrides = try #require(a.overridesDoc)
        #expect(overrides.pins.live.isEmpty)
        #expect(overrides.pins.tombstones.count == 1)
        // A source that shows up later from an older view cannot undo it.
        let late = SyncTestDevice(cloud: cloud, id: F.devC, clock: ClockBox(), local: F.snapshot(sources: [s]))
        cloud.deliverPending()
        await late.start()
        await SyncTestDevice.settle(cloud, [a, late])
        #expect(!late.local.sources.map(\.id).contains(s.id))
    }

    @Test func pendingDeletionsClearOnlyAfterTheirTombstonesWerePushed() async throws {
        let (a, cloud, _, s) = try await Self.deleteBeforeJoin(cloudHasSourcesKey: false)
        cloud.quotaExceeded = true  // the join's push is rejected
        await a.deliver(KeyValueSyncChange(reason: .initialSync, keys: []))
        #expect(a.engine.availability == .problem(.quotaExceeded))
        let held = try #require(await a.store.load().state.bases[SyncEngineStateKeys.pendingDeletes])
        #expect(!held.isEmpty)
        #expect(a.engine.documents.isEmpty)  // round 4: a rejected join keeps nothing it merged
        cloud.quotaExceeded = false
        await a.engine.refresh(local: { a.local })
        #expect(try #require(a.sourcesDoc).tombstones[s.id] != nil)  // pushed
        #expect(await a.store.load().state.bases[SyncEngineStateKeys.pendingDeletes] == nil)
    }

    // MARK: (d) a switch is persisted, and stays pull-only

    @Test func aSwitchIsPersistedAndPullOnly() async throws {
        let cloud = InMemoryCloud(), clock = ClockBox()
        let a = SyncTestDevice(cloud: cloud, id: F.devA, clock: clock, local: F.snapshot(sources: [F.source("S")]))
        await a.start()
        #expect(await a.store.load().state.bases[SyncKeys.sources] != nil)  // a base exists before the switch
        let newFingerprint = Data(repeating: 8, count: 32)
        a.probe.state = .available(fingerprint: newFingerprint)
        let writes = a.kvs.writes
        let outcome = await a.deliver(KeyValueSyncChange(reason: .accountChange, keys: []))
        #expect(outcome.isEmpty)
        #expect(!a.engine.isAwaitingCloudContact)  // the account change is contact
        #expect(a.kvs.writes == writes)  // pull-only
        let disk = await a.store.load().state
        #expect(disk.accountFingerprint == newFingerprint)
        #expect(disk.conflicts.isEmpty)  // the old account's conflict rows are gone (base reuse is pinned by P14)
        #expect(disk.bases[SyncEngineStateKeys.pushHold] != nil)
        // After a restart with no signal, the cached bytes of the untrusted window stay pull-only.
        let restarted = a.restarted()
        await restarted.start(awaitInitialSync: false)
        #expect(restarted.engine.isPushHeld)
        #expect(await restarted.store.load().state.accountFingerprint == newFingerprint)
        #expect(restarted.kvs.writes == writes)
    }
}
