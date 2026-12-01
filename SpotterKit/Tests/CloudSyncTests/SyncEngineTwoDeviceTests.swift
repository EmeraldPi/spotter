import Foundation
import SpotterModels
import Testing

@testable import CloudSync

@MainActor
struct SyncEngineTwoDeviceTests {
    typealias F = SyncFixtures

    private static func pair(
        a: SyncSnapshot = SyncSnapshot(), b: SyncSnapshot = SyncSnapshot()
    ) -> (cloud: InMemoryCloud, clock: ClockBox, a: SyncTestDevice, b: SyncTestDevice) {
        let cloud = InMemoryCloud(), clock = ClockBox()
        return (
            cloud, clock, SyncTestDevice(cloud: cloud, id: F.devA, clock: clock, local: a),
            SyncTestDevice(cloud: cloud, id: F.devB, clock: clock, local: b)
        )
    }

    /// The device that raised the conflict row: exactly one of the two must hold exactly one.
    private static func holder(_ p: (cloud: InMemoryCloud, clock: ClockBox, a: SyncTestDevice, b: SyncTestDevice))
        -> SyncTestDevice
    {
        #expect(p.a.engine.conflicts.count + p.b.engine.conflicts.count == 1)
        return p.a.engine.conflicts.isEmpty ? p.b : p.a
    }

    // MARK: first join

    @Test func firstJoinUnionsBothSidesAndDeletesNothing() async {
        let s1 = F.source("One"), s2 = F.source("Two")
        let p = Self.pair(
            a: F.snapshot(favorites: [F.team("nba", "1")], sources: [s1], pins: [F.pin("espn", s1.id, "a")]),
            b: F.snapshot(favorites: [F.team("nfl", "2")], sources: [s2], pins: [F.pin("fox", s2.id, "b")]))
        await p.a.start()
        p.cloud.deliverPending()
        await p.b.start()  // joins A's cloud copy
        #expect(p.b.lastOutcome.sourceEffects.added == [s1.id])
        #expect(p.b.lastOutcome.sourceEffects.deleted.isEmpty)
        await SyncTestDevice.settle(p.cloud, [p.a, p.b])
        for d in [p.a, p.b] {
            #expect(Set(d.local.sources.map(\.id)) == [s1.id, s2.id])
            #expect(Set(d.local.preferences.favoriteTeams.map(\.key.leagueID)) == ["nba", "nfl"])
            #expect(Set(d.local.overrides.pins.map(\.networkKey)) == ["espn", "fox"])
        }
        #expect(p.a.sourcesDoc?.tombstones.isEmpty == true)
    }

    @Test func joiningNeverLetsLocalDefaultsOutrankCloudValues() async {
        let p = Self.pair(a: F.snapshot(favorites: [F.team("nba", "1")], appearance: .dark))
        await p.a.start()
        clockTick(p.clock)
        p.cloud.deliverPending()
        await p.b.start()  // fresh install: default appearance
        #expect(p.b.local.preferences.appearance == .dark)
        await SyncTestDevice.settle(p.cloud, [p.a, p.b])
        #expect(p.a.local.preferences.appearance == .dark)
        #expect(p.a.prefsDoc?.appearance.value == .dark)
    }

    @Test func purgeShapeFreshStateEmptySnapshotPopulatedCloudRestoresEverything() async throws {
        let s1 = F.source("One"), s2 = F.source("Two")
        let p = Self.pair(a: F.snapshot(favorites: [F.team("nba", "1")], sources: [s1, s2], pins: [F.pin("espn", s1.id, "a")]))
        await p.a.start()
        let cloudBefore = SyncKeys.all.map { p.a.kvs.peek($0) }
        clockTick(p.clock)
        p.cloud.deliverPending()
        await p.b.start()  // fresh state file, empty snapshot
        let outcome = p.b.lastOutcome
        #expect(outcome.sourceEffects.added == [s1.id, s2.id])
        #expect(outcome.sourceEffects.deleted.isEmpty)
        #expect(outcome.sources?.map(\.id) == [s1.id, s2.id])
        #expect(outcome.preferences?.favoriteTeams.count == 1)
        #expect(outcome.overrides?.pins.count == 1)
        await SyncTestDevice.settle(p.cloud, [p.a, p.b])
        #expect(try #require(p.b.sourcesDoc).tombstones.isEmpty)  // no tombstones fabricated
        #expect(p.a.local.sources.count == 2)
        // The cloud copy itself never changed content.
        #expect(p.a.sourcesDoc?.sources.map(\.id) == [s1.id, s2.id])
        _ = cloudBefore
    }

    @Test func purgeWithSurvivingStateFileStillRestoresInsteadOfDeleting() async throws {
        let s1 = F.source("One")
        let p = Self.pair(a: F.snapshot(favorites: [F.team("nba", "1")], sources: [s1]))
        await p.a.start()
        let restarted = p.a.restarted(local: SyncSnapshot())  // local stores were purged, sync.json survived
        await restarted.start()
        #expect(restarted.lastOutcome.sourceEffects.added == [s1.id])
        #expect(restarted.lastOutcome.sourceEffects.deleted.isEmpty)
        #expect(restarted.local.sources.map(\.id) == [s1.id])
        #expect(restarted.local.preferences.favoriteTeams.count == 1)
        #expect(try #require(restarted.sourcesDoc).tombstones.isEmpty)
    }

    // MARK: effects and conflicts

    @Test func deleteOnOneDeviceIsADeletedEffectOnTheOther() async {
        let s1 = F.source("One"), s2 = F.source("Two")
        let p = Self.pair(a: F.snapshot(sources: [s1, s2]))
        await p.a.start()
        p.cloud.deliverPending()
        await p.b.start()
        await SyncTestDevice.settle(p.cloud, [p.a, p.b])
        #expect(p.b.local.sources.count == 2)
        clockTick(p.clock)
        await p.a.edit {
            $0.sources.removeAll { $0.id == s1.id }
            $0.deletedSources = [s1.id]
        }
        p.cloud.deliverPending()
        let outcome = await p.b.deliver(p.b.kvs.inner.takeDeliveredChanges()[0])
        #expect(outcome.sourceEffects.deleted == [s1.id])
        #expect(p.b.local.sources.map(\.id) == [s2.id])
    }

    @Test func renameOnBothSidesGivesOneConflictAndBothReplicasConverge() async throws {
        let s = F.source("Original")
        let p = Self.pair(a: F.snapshot(sources: [s]))
        await p.a.start()
        p.cloud.deliverPending()
        await p.b.start()
        await SyncTestDevice.settle(p.cloud, [p.a, p.b])
        clockTick(p.clock)
        await p.a.edit { $0.sources[0].name = "From A" }
        clockTick(p.clock)
        await p.b.edit { $0.sources[0].name = "From B" }
        await SyncTestDevice.settle(p.cloud, [p.a, p.b])
        #expect(p.a.local.sources[0].name == p.b.local.sources[0].name)
        #expect(p.a.local.sources[0].name == "From B")  // the later edit wins quietly
        let h = Self.holder(p)
        #expect(h.engine.conflicts.first?.field == .name)
        #expect(h.engine.conflicts.first?.kept == "From B")
        #expect(h.engine.conflicts.first?.other == "From A")
        #expect(await h.store.load().state.conflicts == h.engine.conflicts)
        #expect(p.b.engine.documents == p.a.engine.documents)
    }

    @Test func oneSidedRenameIsRenamedWithNoConflict() async {
        let s = F.source("Original")
        let p = Self.pair(a: F.snapshot(sources: [s]))
        await p.a.start()
        p.cloud.deliverPending()
        await p.b.start()
        await SyncTestDevice.settle(p.cloud, [p.a, p.b])
        clockTick(p.clock)
        await p.a.edit { $0.sources[0].name = "Renamed" }
        p.cloud.deliverPending()
        let outcome = await p.b.deliver(p.b.kvs.inner.takeDeliveredChanges()[0])
        #expect(outcome.sourceEffects.renamed == [s.id])
        #expect(outcome.newConflicts.isEmpty)
    }

    @Test func effectGranularityIsPreserved() async {
        let s = F.source("Xt", server: "http://one.example:8080")
        let p = Self.pair(a: F.snapshot(sources: [s]))
        await p.a.start()
        p.cloud.deliverPending()
        await p.b.start()
        await SyncTestDevice.settle(p.cloud, [p.a, p.b])

        clockTick(p.clock)
        await p.a.edit { $0.sources[0].isEnabled = false }
        p.cloud.deliverPending()
        var outcome = await p.b.deliver(p.b.kvs.inner.takeDeliveredChanges()[0])
        #expect(outcome.sourceEffects.enabledChanged == [s.id])
        #expect(outcome.sourceEffects.connectionChanged.isEmpty && outcome.sourceEffects.renamed.isEmpty)

        clockTick(p.clock)
        await p.a.edit { $0.sources[0].xtreamServer = URL(string: "http://two.example:8080") }
        p.cloud.deliverPending()
        outcome = await p.b.deliver(p.b.kvs.inner.takeDeliveredChanges()[0])
        #expect(outcome.sourceEffects.connectionChanged == [s.id])
        #expect(outcome.sourceEffects.renamed.isEmpty && outcome.sourceEffects.enabledChanged.isEmpty)
    }

    @Test func resolveUseOtherStampsTheChosenValueFreshSoItWinsEverywhere() async throws {
        let s = F.source("Original")
        let p = Self.pair(a: F.snapshot(sources: [s]))
        await p.a.start()
        p.cloud.deliverPending()
        await p.b.start()
        await SyncTestDevice.settle(p.cloud, [p.a, p.b])
        clockTick(p.clock)
        await p.a.edit { $0.sources[0].name = "From A" }
        clockTick(p.clock)
        await p.b.edit { $0.sources[0].name = "From B" }
        await SyncTestDevice.settle(p.cloud, [p.a, p.b])
        let h = Self.holder(p)
        let row = try #require(h.engine.conflicts.first)
        clockTick(p.clock)
        let outcome = await h.engine.resolve(row, useOther: true, local: h.local)
        h.apply(outcome)
        #expect(h.local.sources[0].name == "From A")
        #expect(h.engine.conflicts.isEmpty)
        await SyncTestDevice.settle(p.cloud, [p.a, p.b])
        #expect(p.a.local.sources[0].name == "From A")
        #expect(p.b.local.sources[0].name == "From A")
    }

    @Test func resolveKeepAndDismissDropTheRowWithoutChangingData() async throws {
        let s = F.source("Original")
        let p = Self.pair(a: F.snapshot(sources: [s]))
        await p.a.start()
        p.cloud.deliverPending()
        await p.b.start()
        await SyncTestDevice.settle(p.cloud, [p.a, p.b])
        clockTick(p.clock)
        await p.a.edit { $0.sources[0].name = "From A" }
        clockTick(p.clock)
        await p.b.edit { $0.sources[0].name = "From B" }
        await SyncTestDevice.settle(p.cloud, [p.a, p.b])
        let h = Self.holder(p)
        let row = try #require(h.engine.conflicts.first)
        let writes = h.kvs.writes
        let keep = await h.engine.resolve(row, useOther: false, local: h.local)
        #expect(keep == SyncEngineOutcome())
        #expect(h.engine.conflicts.isEmpty)
        #expect(h.kvs.writes == writes)
        // dismiss on an already-gone row is harmless; on a live row it drops it.
        await h.engine.dismiss(row)
        #expect(h.engine.conflicts.isEmpty)
        #expect(h.local.sources[0].name == "From B")
    }

    @Test func dismissDropsTheRowAndPersistsIt() async throws {
        let s = F.source("Original")
        let p = Self.pair(a: F.snapshot(sources: [s]))
        await p.a.start()
        p.cloud.deliverPending()
        await p.b.start()
        await SyncTestDevice.settle(p.cloud, [p.a, p.b])
        clockTick(p.clock)
        await p.a.edit { $0.sources[0].name = "From A" }
        clockTick(p.clock)
        await p.b.edit { $0.sources[0].name = "From B" }
        await SyncTestDevice.settle(p.cloud, [p.a, p.b])
        let h = Self.holder(p)
        let row = try #require(h.engine.conflicts.first)
        await h.engine.dismiss(row)
        #expect(h.engine.conflicts.isEmpty)
        #expect(await h.store.load().state.conflicts.isEmpty)
    }

    @Test func conflictRowsAreKeptAcrossARestartAndNeverRaisedTwice() async throws {
        let s = F.source("Original")
        let p = Self.pair(a: F.snapshot(sources: [s]))
        await p.a.start()
        p.cloud.deliverPending()
        await p.b.start()
        await SyncTestDevice.settle(p.cloud, [p.a, p.b])
        clockTick(p.clock)
        await p.a.edit { $0.sources[0].name = "From A" }
        clockTick(p.clock)
        await p.b.edit { $0.sources[0].name = "From B" }
        await SyncTestDevice.settle(p.cloud, [p.a, p.b])
        let h = Self.holder(p)
        let restarted = h.restarted()
        await restarted.start()
        #expect(restarted.engine.conflicts.count == 1)
        #expect(restarted.lastOutcome.newConflicts.isEmpty)
    }

    // MARK: preferences / overrides convergence

    @Test func concurrentPreferenceEditsConverge() async {
        let p = Self.pair(a: F.snapshot(favorites: [F.team("nba", "1"), F.team("nba", "2")]))
        await p.a.start()
        p.cloud.deliverPending()
        await p.b.start()
        await SyncTestDevice.settle(p.cloud, [p.a, p.b])
        clockTick(p.clock)
        await p.a.edit { $0.preferences.favoriteTeams.removeAll { $0.key.teamID == "1" } }
        clockTick(p.clock)
        await p.b.edit {
            $0.preferences.favoriteTeams.append(F.team("nba", "3"))
            $0.preferences.appearance = .light
        }
        await SyncTestDevice.settle(p.cloud, [p.a, p.b])
        #expect(p.a.local.preferences == p.b.local.preferences)
        #expect(Set(p.a.local.preferences.favoriteTeams.map(\.key.teamID)) == ["2", "3"])
        #expect(p.a.local.preferences.appearance == .light)
    }

    @Test func overridesPinChangesPropagateAndRespectLiveSources() async {
        let s = F.source("S")
        let p = Self.pair(a: F.snapshot(sources: [s]))
        await p.a.start()
        p.cloud.deliverPending()
        await p.b.start()
        await SyncTestDevice.settle(p.cloud, [p.a, p.b])
        clockTick(p.clock)
        await p.a.edit { $0.overrides.pin(ChannelID(sourceID: s.id, key: "x"), sourceID: s.id, networkKey: "espn") }
        await SyncTestDevice.settle(p.cloud, [p.a, p.b])
        #expect(p.b.local.overrides.pins.count == 1)
        clockTick(p.clock)
        await p.b.edit { $0.overrides.unpin(networkKey: "espn", sourceID: s.id) }
        await SyncTestDevice.settle(p.cloud, [p.a, p.b])
        #expect(p.a.local.overrides.pins.isEmpty)
    }

    @Test func aSourceDeletedRemotelyDropsItsPinsOnTheOtherDeviceToo() async throws {
        let s = F.source("S"), keep = F.source("K")
        let p = Self.pair(a: F.snapshot(sources: [s, keep], pins: [F.pin("espn", s.id, "x")]))
        await p.a.start()
        p.cloud.deliverPending()
        await p.b.start()
        await SyncTestDevice.settle(p.cloud, [p.a, p.b])
        #expect(p.b.local.overrides.pins.count == 1)
        clockTick(p.clock)
        await p.a.edit {
            $0.sources.removeAll { $0.id == s.id }
            $0.deletedSources = [s.id]
        }
        await SyncTestDevice.settle(p.cloud, [p.a, p.b])
        #expect(p.b.local.sources.map(\.id) == [keep.id])
        #expect(p.b.local.overrides.pins.isEmpty)
        #expect(try #require(p.b.overridesDoc).pins.live.isEmpty)
    }

    // MARK: three devices, seeded interleavings

    @Test func threeDeviceSeededInterleavingsConvergeToIdenticalDocuments() async throws {
        for seed in 0..<1000 {
            try await SyncConvergenceRun(seed: UInt64(seed)).run()
        }
    }

    private func clockTick(_ clock: ClockBox) { clock.advance(1) }
}
