import Foundation
import SpotterModels
import Testing

@testable import CloudSync

/// Regressions for review round 5: split persistence, payload-free failed outcomes, pins guarded by the merged
/// deletion (newer-schema domain read-only), and resolve effects that match their payload.
@MainActor
struct SyncEngineRound5Tests {
    typealias F = SyncFixtures

    private static func encoded(_ documents: [String: Data]) throws -> Data { try SyncCoding.encode(documents) }

    private static func pair(
        a local: SyncSnapshot
    ) async -> (InMemoryCloud, ClockBox, SyncTestDevice, SyncTestDevice) {
        let cloud = InMemoryCloud(), clock = ClockBox()
        let a = SyncTestDevice(cloud: cloud, id: F.devA, clock: clock, local: local)
        let b = SyncTestDevice(cloud: cloud, id: F.devB, clock: clock)
        await a.start()
        cloud.deliverPending()
        await b.start()
        await SyncTestDevice.settle(cloud, [a, b])
        return (cloud, clock, a, b)
    }

    /// Every effect is backed by the payload: added/changed sources are in it, deleted ones are not.
    private static func expectEffectsMatchPayload(_ outcome: SyncEngineOutcome, sourceLocation: SourceLocation = #_sourceLocation) {
        let effects = outcome.sourceEffects
        guard !effects.isEmpty else { return }
        guard let payload = outcome.sources else {
            Issue.record("effects without a sources payload: \(effects)", sourceLocation: sourceLocation)
            return
        }
        let ids = Set(payload.map(\.id))
        let present = effects.added.union(effects.renamed).union(effects.connectionChanged).union(effects.enabledChanged)
        #expect(present.isSubset(of: ids), "effect for a source missing from the payload", sourceLocation: sourceLocation)
        #expect(effects.deleted.isDisjoint(with: ids), "deleted source still in the payload", sourceLocation: sourceLocation)
    }

    // MARK: (a) split persistence

    @Test func aQuotaRejectedPushPersistsOnlyThePrePassDocuments() async throws {
        let (cloud, clock, a, b) = await Self.pair(a: F.snapshot(favorites: [F.team("nba", "1")], sources: [F.source("S")]))
        cloud.quotaExceeded = true
        clock.advance(5)
        await a.edit { $0.preferences.favoriteTeams.append(F.team("nba", "2")) }  // pass 1 fails: A has news to push
        let committed = await a.store.load().state
        // The cloud brings news; A's next pass merges it but its push is rejected again.
        clock.advance(5)
        let y = F.source("Y")
        cloud.quotaExceeded = false  // B's push lands; A's next one is rejected again
        await b.edit { $0.sources.append(y) }
        cloud.quotaExceeded = true
        cloud.deliverPending()
        _ = a.kvs.inner.takeDeliveredChanges()
        let outcome = await a.deliver(KeyValueSyncChange(reason: .serverChange, keys: SyncKeys.all))
        #expect(outcome.isEmpty)
        let disk = await a.store.load().state
        #expect(try Self.encoded(disk.documents) == Self.encoded(committed.documents))  // byte-identical pre-pass
        #expect(try Self.encoded(a.engine.documents) == Self.encoded(committed.documents))  // nor adopted in memory
        #expect(disk.lastStamp == a.engine.lastIssuedStampForTesting)
        #expect(a.engine.availability == .problem(.quotaExceeded))
        // Once the quota clears the same pass goes through.
        cloud.quotaExceeded = false
        a.apply(await a.engine.refresh(local: { a.local }))
        #expect(a.local.sources.map(\.id).contains(y.id))
        #expect(a.prefsDoc?.preferences.favoriteTeams.count == 2)
    }

    @Test func aRejectedPushFollowedByAFailedSaveLeavesPrePassDurabilityAndNoStampIsReused() async throws {
        let cloud = InMemoryCloud(), clock = ClockBox()
        let b = SyncTestDevice(cloud: cloud, id: F.devB, clock: clock, local: F.snapshot(sources: [F.source("Theirs")]))
        await b.start()
        let a = SyncTestDevice(
            cloud: cloud, id: F.devA, clock: clock, local: F.snapshot(favorites: [F.team("nba", "1")], sources: [F.source("Mine")]))
        await a.start(awaitInitialSync: false)
        cloud.deliverPending()  // the cloud copy reaches the cache only after the start
        _ = a.kvs.inner.takeDeliveredChanges()
        let dir = a.file.deletingLastPathComponent()
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: dir.path) }
        cloud.quotaExceeded = true
        var fileAtPush: Data?
        let file = a.file
        a.engine.beforePushForTesting = {
            fileAtPush = try? Data(contentsOf: file)  // save 1 is on disk by now
            try? FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: dir.path)  // every later save fails
        }
        clock.advance(5)
        await a.deliver(KeyValueSyncChange(reason: .initialSync, keys: SyncKeys.all))  // the join stamps in-pass, then fails
        a.engine.beforePushForTesting = nil
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: dir.path)
        #expect(a.engine.availability == .problem(.quotaExceeded))
        #expect(try Data(contentsOf: a.file) == #require(fileAtPush))  // the post-failure save never landed
        let disk = await a.store.load().state
        #expect(disk.documents.isEmpty)  // pre-pass: the join's tombstones/merge never reached the disk
        let issued = try #require(a.engine.lastIssuedStampForTesting)
        #expect(disk.lastStamp == issued)  // save 1 carried every stamp the pass issued
        // Restart with NO wall-clock advance: every stamp A pushes from now on is newer than anything it issued.
        cloud.quotaExceeded = false
        let restarted = a.restarted()
        await restarted.start(awaitInitialSync: false)
        await restarted.deliver(KeyValueSyncChange(reason: .initialSync, keys: SyncKeys.all))
        await restarted.edit { $0.preferences.favoriteTeams.append(F.team("nba", "2")) }
        var pushedByA: [SyncStamp] = []
        if let doc = restarted.prefsDoc { pushedByA += SyncStampScan.stamps(in: doc) }
        if let doc = restarted.sourcesDoc { pushedByA += SyncStampScan.stamps(in: doc) }
        if let doc = restarted.overridesDoc { pushedByA += SyncStampScan.stamps(in: doc) }
        pushedByA = pushedByA.filter { $0.device == disk.device }
        #expect(!pushedByA.isEmpty)
        #expect(pushedByA.allSatisfy { $0 > issued })
    }

    // MARK: (b) failed passes deliver nothing; the retry recomputes

    @Test func aRetryAfterTheCloudChangedAppliesTheRemovalOnceAndNeverUndoesIt() async throws {
        let s = F.source("S"), keep = F.source("Keep")
        let (cloud, clock, a, b) = await Self.pair(a: F.snapshot(favorites: [F.team("nba", "1")], sources: [s, keep]))
        clock.advance(5)
        await b.edit {
            $0.sources.removeAll { $0.id == s.id }
            $0.deletedSources = [s.id]
        }
        cloud.deliverPending()
        _ = a.kvs.inner.takeDeliveredChanges()
        cloud.quotaExceeded = true
        clock.advance(5)
        let failed = await a.edit { $0.preferences.favoriteTeams.append(F.team("nba", "2")) }
        #expect(failed.sources == nil && failed.overrides == nil && failed.preferences == nil)
        #expect(failed.sourceEffects.isEmpty && failed.newConflicts.isEmpty)
        #expect(a.local.sources.map(\.id).contains(s.id))  // nothing was applied
        // The cloud changes again before the retry.
        clock.advance(5)
        cloud.quotaExceeded = false
        await b.edit { $0.sources[0].name = "Keep renamed" }
        cloud.deliverPending()
        _ = a.kvs.inner.takeDeliveredChanges()
        cloud.quotaExceeded = false
        let retry = try #require(await a.engine.refresh(local: { a.local }))
        a.apply(retry)
        Self.expectEffectsMatchPayload(retry)
        #expect(retry.sourceEffects.deleted == [s.id])
        #expect(a.local.sources.map(\.name) == ["Keep renamed"])
        await SyncTestDevice.settle(cloud, [a, b])
        for device in [a, b] { #expect(device.local.sources.map(\.id) == [keep.id]) }
        #expect(try #require(a.sourcesDoc).tombstones[s.id] != nil)
    }

    @Test func aSnapshotOnlyDeletionSurvivesARejectedJoinAsAQueuedIntentAndLandsOnRetry() async throws {
        let cloud = InMemoryCloud(), clock = ClockBox()
        let s = F.source("S"), other = F.source("Other"), mine = F.source("Mine")
        let b = SyncTestDevice(cloud: cloud, id: F.devB, clock: clock, local: F.snapshot(sources: [s, other]))
        await b.start()
        let a = SyncTestDevice(cloud: cloud, id: F.devA, clock: clock, local: F.snapshot(sources: [mine]))
        await a.start(awaitInitialSync: false)
        cloud.deliverPending()  // the cloud copy reaches the cache only after the start
        _ = a.kvs.inner.takeDeliveredChanges()
        cloud.quotaExceeded = true
        clock.advance(5)
        a.local.deletedSources = [s.id]  // reported once, in the join call only
        let failed = await a.deliver(KeyValueSyncChange(reason: .initialSync, keys: SyncKeys.all))
        #expect(failed.isEmpty)
        a.local.deletedSources = []  // the one-shot report is consumed
        #expect(await a.store.load().state.bases[SyncEngineStateKeys.pendingDeletes] != nil)
        cloud.quotaExceeded = false
        clock.advance(5)
        let retry = try #require(await a.engine.refresh(local: { a.local }))
        a.apply(retry)
        Self.expectEffectsMatchPayload(retry)
        #expect(try #require(a.sourcesDoc).tombstones[s.id] != nil)
        #expect(Set(a.local.sources.map(\.id)) == [mine.id, other.id])
        await SyncTestDevice.settle(cloud, [a, b])
        #expect(!b.local.sources.map(\.id).contains(s.id))
    }

    @Test func editsMadeBetweenARejectedPassAndItsRetryApplyToTheRetriedState() async throws {
        let s = F.source("S"), t = F.source("T")
        let (cloud, clock, a, b) = await Self.pair(a: F.snapshot(favorites: [F.team("nba", "1")], sources: [s, t]))
        clock.advance(5)
        let y = F.source("Y")
        await b.edit { $0.sources.append(y) }
        cloud.deliverPending()
        _ = a.kvs.inner.takeDeliveredChanges()
        cloud.quotaExceeded = true
        clock.advance(5)
        let failed = await a.edit { $0.preferences.favoriteTeams.append(F.team("nba", "2")) }
        #expect(failed.isEmpty)
        // The user deletes every source they can see except S, and renames S.
        clock.advance(5)
        var userDeleted: Set<SourceID> = []
        await a.edit {
            userDeleted = Set($0.sources.map(\.id)).subtracting([s.id])
            $0.sources.removeAll { $0.id != s.id }
            $0.sources[0].name = "S renamed"
            $0.deletedSources = userDeleted
        }
        #expect(userDeleted == [t.id])  // Y never reached the stores
        cloud.quotaExceeded = false
        let retry = try #require(await a.engine.refresh(local: { a.local }))
        a.apply(retry)
        Self.expectEffectsMatchPayload(retry)
        await SyncTestDevice.settle(cloud, [a, b])
        for device in [a, b] {
            let ids = Set(device.local.sources.map(\.id))
            #expect(ids.isDisjoint(with: userDeleted))  // no deletion was skipped
            #expect(device.local.sources.first { $0.id == s.id }?.name == "S renamed")  // no rename was skipped
            #expect(ids.contains(y.id))
        }
        #expect(a.engine.documents == b.engine.documents)
    }

    // MARK: (c) a newer-schema sources domain is read-only, pins included

    @Test func aNewerSchemaSourcesDomainKeepsTheCloudPinAndSourceThroughALocalDeleteIntent() async throws {
        let cloud = InMemoryCloud(), clock = ClockBox()
        let s = F.source("S"), keep = F.source("Keep")
        let a = SyncTestDevice(
            cloud: cloud, id: F.devA, clock: clock, local: F.snapshot(sources: [s, keep], pins: [F.pin("espn", s.id, "x")]))
        await a.start()
        let raw = cloud.device()
        let future = Data(#"{"schema":99,"writer":"00000000-0000-0000-0000-0000000000B2","body":{"unknown":true}}"#.utf8)
        raw.set(future, forKey: SyncKeys.sources)
        cloud.deliverPending()
        await a.drain()
        #expect(a.engine.availability == .problem(.newerSchema))
        let overridesBytes = a.kvs.peek(SyncKeys.overrides)
        #expect(a.overridesDoc?.pins.live.keys.contains { $0.sourceID == s.id } == true)
        clock.advance(5)
        let outcome = await a.edit {
            $0.sources.removeAll { $0.id == s.id }  // the pin stays in the snapshot
            $0.deletedSources = [s.id]
        }
        #expect(a.kvs.peek(SyncKeys.sources) == future)  // the domain is untouched
        #expect(a.kvs.peek(SyncKeys.overrides) == overridesBytes)  // no pin change reached the cloud
        #expect(a.overridesDoc?.pins.live.keys.contains { $0.sourceID == s.id } == true)
        #expect(a.overridesDoc?.pins.tombstones.isEmpty == true)
        let stored = try #require(a.engine.documents[SyncKeys.overrides].flatMap { try? SyncCoding.decode(OverridesSyncDocument.self, from: $0) })
        #expect(stored.pins.live.keys.contains { $0.sourceID == s.id })  // nor locally
        #expect(a.local.overrides.pins.contains { $0.sourceID == s.id })
        #expect(outcome.sources == nil && outcome.sourceEffects.isEmpty && outcome.overrides == nil)
    }

    @Test func aFirstJoinUnderANewerSchemaSourcesKeyNeverTombstonesTheCloudPinOfADeletedSource() async throws {
        let cloud = InMemoryCloud(), clock = ClockBox()
        let s = F.source("S"), keep = F.source("Keep")
        let b = SyncTestDevice(
            cloud: cloud, id: F.devB, clock: clock, local: F.snapshot(sources: [s, keep], pins: [F.pin("espn", s.id, "x")]))
        await b.start()
        let future = Data(#"{"schema":99,"writer":"00000000-0000-0000-0000-0000000000B2","body":{"unknown":true}}"#.utf8)
        cloud.device().set(future, forKey: SyncKeys.sources)
        let a = SyncTestDevice(
            cloud: cloud, id: F.devA, clock: clock, local: F.snapshot(sources: [keep], pins: [F.pin("espn", s.id, "x")]))
        cloud.deliverPending()
        await a.start(awaitInitialSync: false)
        _ = a.kvs.inner.takeDeliveredChanges()
        clock.advance(5)
        a.local.deletedSources = [s.id]  // a delete intent for a source only the unreadable domain could confirm
        await a.deliver(KeyValueSyncChange(reason: .initialSync, keys: SyncKeys.all))  // first join
        #expect(a.kvs.peek(SyncKeys.sources) == future)
        let overrides = try #require(a.overridesDoc)
        #expect(overrides.pins.live.keys.contains { $0.sourceID == s.id })
        #expect(overrides.pins.tombstones.isEmpty)
    }

    // MARK: (d) resolve effects match the payload

    @Test func useOtherReportsOnlyEffectsItsPayloadCarriesWhenTheSameSourceIsDeletedMeanwhile() async throws {
        let s = F.source("Original")
        let (cloud, clock, a, b) = await Self.pair(a: F.snapshot(sources: [s]))
        clock.advance(1)
        await b.edit { $0.sources[0].name = "First" }
        cloud.deliverPending()  // B's push is in A's store, its event still queued
        clock.advance(1)
        await a.edit { $0.sources[0].name = "Second" }
        let row = try #require(a.engine.conflicts.first)
        #expect(row.kept == "Second" && row.other == "First")
        // B deletes the source with a stamp newer than A's resolve will carry.
        let resolveTime = clock.date
        clock.advance(100)
        await b.drain()
        await b.edit {
            $0.sources.removeAll { $0.id == s.id }
            $0.deletedSources = [s.id]
        }
        cloud.deliverPending()
        _ = a.kvs.inner.takeDeliveredChanges()
        clock.date = resolveTime  // A's wall clock is behind B's
        let outcome = try #require(await a.engine.resolve(row, useOther: true, local: { a.local }))
        a.apply(outcome)
        Self.expectEffectsMatchPayload(outcome)
        #expect(outcome.sourceEffects.deleted == [s.id])
        #expect(outcome.sourceEffects.renamed.isEmpty)
        #expect(a.local.sources.isEmpty)
    }
}
