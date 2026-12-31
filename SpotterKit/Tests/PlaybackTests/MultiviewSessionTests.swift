import Foundation
import SpotterModels
import Testing
@testable import Playback

/// Builds sessions whose controllers use fake engines that write to one shared, ordered trace.
@MainActor
private final class Harness {
    var engines: [FakePlaybackEngine] = []
    var trace: [String] = []
    var controllersMade = 0
    var behavior: FakePlaybackEngine.LoadBehavior = .immediate
    var unavailable: Set<SourceID> = []
    static let otherSource = SourceID(rawValue: UUID(uuidString: "00000000-0000-0000-0000-0000000000B2")!)

    func request(_ key: String, source: SourceID) -> PlaybackRequest {
        let channel = Channel(
            id: ChannelID(sourceID: source, key: key), sourceID: source, name: key, normalizedName: key,
            streamURL: URL(string: "https://\(key).example.invalid/s")!)
        let queue = PlaybackQueue(
            candidates: [PlaybackCandidate(channel: channel, sourceName: "S")], selected: channel.id)!
        return PlaybackRequest(game: PlaybackFixtures.game(id: key), kind: .broadcast, queue: queue)
    }

    func request(_ key: String, extra: [String] = [], game: Game? = nil) -> PlaybackRequest {
        let keys = [key] + extra
        let queue = PlaybackQueue(candidates: keys.map(PlaybackFixtures.candidate), selected: PlaybackFixtures.id(key))!
        return PlaybackRequest(game: game ?? PlaybackFixtures.game(id: key), kind: .broadcast, queue: queue)
    }

    func makeSession(active: Bool = true, limit: Int = 4) -> MultiviewSession {
        let session = MultiviewSession(sourceAvailability: { [self] in !unavailable.contains($0) }, controllerFactory: { [self] request in
            controllersMade += 1
            let name = request.queue.current.channel.name
            return PlaybackController(
                request: request,
                engineFactory: { [self] _ in
                    let engine = FakePlaybackEngine()
                    engine.name = name
                    engine.behavior = behavior
                    engine.trace = { [self] in trace.append($0) }
                    engines.append(engine)
                    return engine
                })
        })
        session.setVisibleLimit(limit)
        session.setActive(active)
        return session
    }

    var active: [FakePlaybackEngine] { engines.filter { $0.stopCount == 0 } }
    var activePrimaries: [FakePlaybackEngine] { active.filter { $0.lastRole == .primary } }
    var nonzeroVolume: [FakePlaybackEngine] { active.filter { $0.volume != 0 } }
    func engines(_ name: String) -> [FakePlaybackEngine] { engines.filter { $0.name == name } }
    func index(_ event: String, after start: Int = 0) -> Int? {
        trace.indices.dropFirst(start).first { trace[$0] == event }
    }
    func clearTrace() { trace = [] }
}

@MainActor
struct MultiviewSessionTests {
    private func fail(_ harness: Harness, _ name: String) {
        harness.active.first { $0.name == name }?.emit(.failed(.refused))
    }

    // MARK: Admission and invariants

    @Test func emptySessionHasNothing() {
        let session = MultiviewSession()
        #expect(session.tiles.isEmpty)
        #expect(session.audibleTileID == nil)
        #expect(session.primaryTileID == nil)
        #expect(session.visibleTileIDs.isEmpty)
        #expect(session.visibleLimit == 2)
    }

    @Test func setVisibleLimitInvalidIsNoOp() {
        let session = MultiviewSession()
        for bad in [-1, 0, 1, 3, 5] {
            session.setVisibleLimit(bad)
            #expect(session.visibleLimit == 2)
        }
        session.setVisibleLimit(4)
        #expect(session.visibleLimit == 4)
        session.setVisibleLimit(3)
        #expect(session.visibleLimit == 4)
    }

    // MARK: Pinning (the big tile of the featured layout)

    @Test func pinFeaturesAndUnmutesWithoutReloading() async {
        let h = Harness()
        let session = h.makeSession()
        for key in ["a", "b", "c"] { session.add(h.request(key)) }
        await settle()
        let ids = session.tiles.map(\.id)
        #expect(session.pinnedTileID == ids[0])
        h.clearTrace()
        session.pin(tileID: ids[2])
        await settle()
        #expect(session.pinnedTileID == ids[2] && session.audibleTileID == ids[2])
        #expect(session.primaryTileID == ids[0])
        #expect(h.engines.count == 3 && h.active.count == 3)
        #expect(!h.trace.contains { $0.contains("load") || $0.contains("stop") })
        session.pin(tileID: UUID())
        #expect(session.pinnedTileID == ids[2])
    }

    @Test func unmutingAnotherTileKeepsThePinnedOne() async {
        let h = Harness()
        let session = h.makeSession()
        for key in ["a", "b"] { session.add(h.request(key)) }
        let ids = session.tiles.map(\.id)
        session.selectAudio(tileID: ids[1])
        #expect(session.pinnedTileID == ids[0] && session.audibleTileID == ids[1])
    }

    @Test func removingThePinnedTileFeaturesTheAudibleOne() async {
        let h = Harness()
        let session = h.makeSession()
        for key in ["a", "b", "c"] { session.add(h.request(key)) }
        let ids = session.tiles.map(\.id)
        session.selectAudio(tileID: ids[2])
        session.remove(tileID: ids[0])
        #expect(session.pinnedTileID == ids[2])
        session.stopAll()
        #expect(session.pinnedTileID == nil)
    }

    @Test func enteringTheFeaturedLayoutFeaturesTheAudibleTile() async {
        let h = Harness()
        let session = h.makeSession()
        for key in ["a", "b"] { session.add(h.request(key)) }
        let ids = session.tiles.map(\.id)
        session.selectAudio(tileID: ids[1])
        session.layout = .focus
        #expect(session.pinnedTileID == ids[1])
    }

    @Test func onlyLeavingTheGridFeaturesTheAudibleTile() async {
        let h = Harness()
        let session = h.makeSession()
        for key in ["a", "b"] { session.add(h.request(key)) }
        let ids = session.tiles.map(\.id)
        session.selectAudio(tileID: ids[1])
        session.layout = .side
        #expect(session.pinnedTileID == ids[1])
        // Between the two featured layouts the pinned tile stays, whichever tile has the sound.
        session.selectAudio(tileID: ids[0])
        session.layout = .focus
        #expect(session.pinnedTileID == ids[1])
    }

    @Test func theLayoutButtonCyclesThroughEveryLayout() {
        #expect(MultiviewLayout.grid.next == .focus)
        #expect(MultiviewLayout.focus.next == .side)
        #expect(MultiviewLayout.side.next == .grid)
    }

    @Test func capacityFollowsVisibleLimitWithoutAllocating() async {
        let h = Harness()
        let portrait = h.makeSession(limit: 2)
        portrait.add(h.request("a"))
        portrait.add(h.request("b"))
        let made = h.controllersMade
        #expect(portrait.add(h.request("c")) == .full(limit: 2))
        #expect(h.controllersMade == made)
        #expect(portrait.tiles.count == 2)

        let expanded = h.makeSession(limit: 4)
        for key in ["a", "b", "c", "d"] { expanded.add(h.request(key)) }
        #expect(expanded.add(h.request("e")) == .full(limit: 4))
        #expect(expanded.tiles.count == 4)
    }

    @Test func previewAddHasNoSideEffects() async {
        let h = Harness()
        let session = h.makeSession(limit: 2)
        #expect(session.previewAdd(h.request("a")) == .available)
        #expect(h.controllersMade == 0 && session.tiles.isEmpty && h.engines.isEmpty)
        let a = session.add(h.request("a"))
        guard case .added(let aID) = a else { Issue.record("expected added"); return }
        session.add(h.request("b"))
        await settle()
        let engines = h.engines.count
        let trace = h.trace
        let made = h.controllersMade
        #expect(session.previewAdd(h.request("c")) == .full(limit: 2))
        #expect(session.previewAdd(h.request("a")) == .existing(tileID: aID))
        #expect(h.controllersMade == made && h.engines.count == engines && h.trace == trace)
    }

    @Test func duplicateReturnsTileIDEvenWhenFull() async {
        let h = Harness()
        let session = h.makeSession(limit: 2)
        guard case .added(let a) = session.add(h.request("a")) else { Issue.record("a"); return }
        session.add(h.request("b"))
        #expect(session.add(h.request("a")) == .existing(a))
        #expect(session.tiles.count == 2)
    }

    @Test func hiddenDuplicateBecomesSelectedAndVisible() async {
        let h = Harness()
        let session = h.makeSession(limit: 4)
        for key in ["a", "b", "c"] { session.add(h.request(key)) }
        session.setVisibleLimit(2)
        let hidden = session.tiles[2].id
        #expect(!session.visibleTileIDs.contains(hidden))
        #expect(session.add(h.request("c")) == .existing(hidden))
        #expect(session.audibleTileID == hidden && session.primaryTileID == session.tiles[0].id)
        #expect(session.visibleTileIDs.contains(hidden))
        await settle()
        #expect(h.active.count == 2)
    }

    @Test func terminalOrPausedDuplicateNeverRevives() async {
        let h = Harness()
        let session = h.makeSession()
        session.add(h.request("a"))
        session.add(h.request("b"))
        session.add(h.request("c"))
        await settle()
        let audible = session.audibleTileID
        fail(h, "b")
        session.tiles[2].controller.pause()
        await settle()
        let loads = h.engines.count
        #expect(session.add(h.request("b")) == .existing(session.tiles[1].id))
        #expect(session.add(h.request("c")) == .existing(session.tiles[2].id))
        await settle()
        #expect(session.audibleTileID == audible)
        #expect(session.tiles[1].controller.status == .failed)
        #expect(!session.tiles[2].controller.wantsToPlay)
        #expect(h.engines.count == loads)
    }

    @Test func inactiveAddsOpenNothingUntilActivated() async {
        let h = Harness()
        let session = h.makeSession(active: false)
        session.add(h.request("a"))
        session.add(h.request("b"))
        await settle()
        #expect(h.engines.isEmpty)
        #expect(session.audibleTileID == session.tiles[0].id && session.primaryTileID == session.audibleTileID)
        session.selectAudio(tileID: session.tiles[1].id)
        await settle()
        #expect(h.engines.isEmpty)
        session.setActive(true)
        await settle()
        #expect(h.active.count == 2)
        #expect(h.engines("a").first?.lastRole == .primary && h.engines("b").first?.lastRole == .secondary)
        #expect(h.nonzeroVolume.map(\.name) == ["b"])
        session.setActive(false)
        #expect(h.active.isEmpty)
        #expect(session.tiles.count == 2)
    }

    @Test func settledSessionHasOnePrimaryAndOneNonzeroVolume() async {
        let h = Harness()
        let session = h.makeSession()
        for key in ["a", "b", "c", "d"] { session.add(h.request(key)) }
        await settle()
        #expect(h.active.count == 4)
        #expect(h.activePrimaries.count == 1 && h.nonzeroVolume.count == 1)
        #expect(h.activePrimaries[0].name == "a" && h.nonzeroVolume[0].name == "a")
        #expect(session.audibleTileID == session.tiles[0].id && session.primaryTileID == session.audibleTileID)
    }

    // MARK: Transitions

    @Test func differentAudioTileIsVolumeOnly() async {
        let h = Harness()
        let session = h.makeSession()
        for key in ["a", "b", "c"] { session.add(h.request(key)) }
        await settle()
        h.clearTrace()
        let count = h.engines.count
        let a = session.tiles[0].id, b = session.tiles[1].id
        session.selectAudio(tileID: b)
        #expect(session.audibleTileID == b && session.primaryTileID == a)
        await settle()
        #expect(h.trace.allSatisfy { $0.contains(":vol=") })  // volumes only: no stop, load or resume
        #expect(h.index("a:vol=0.0") != nil && h.index("b:vol=1.0") != nil)
        if let mute = h.index("a:vol=0.0"), let unmute = h.index("b:vol=1.0") { #expect(mute < unmute) }
        #expect(h.engines.count == count && h.engines.allSatisfy { $0.stopCount == 0 })
        #expect(h.activePrimaries.map(\.name) == ["a"] && h.nonzeroVolume.map(\.name) == ["b"])
    }

    @Test func primaryPersistsAcrossAudioMoves() async {
        let h = Harness()
        let session = h.makeSession()
        for key in ["a", "b", "c"] { session.add(h.request(key)) }
        await settle()
        let a = session.tiles[0].id
        let loads = h.engines.map(\.loadCount)
        for tile in [2, 1, 0, 2] { session.selectAudio(tileID: session.tiles[tile].id) }
        session.setMuted(true)
        session.setMuted(false)
        await settle()
        #expect(session.primaryTileID == a && session.audibleTileID == session.tiles[2].id)
        #expect(h.engines.map(\.loadCount) == loads && h.engines.allSatisfy { $0.stopCount == 0 })
        #expect(h.activePrimaries.map(\.name) == ["a"] && h.nonzeroVolume.map(\.name) == ["c"])
    }

    @Test func primaryMigratesOnlyOnDeparture() async {
        let h = Harness()
        let session = h.makeSession()
        for key in ["a", "b", "c"] { session.add(h.request(key)) }
        await settle()
        let ids = session.tiles.map(\.id)
        fail(h, "b")
        session.tiles[2].controller.pause()
        await settle()
        #expect(session.primaryTileID == ids[0])  // non-primary departures never move it
        #expect(h.engines("a").count == 1)
        session.remove(tileID: ids[0])
        #expect(session.primaryTileID == nil || session.primaryTileID != ids[0])
        await settle()
        // b failed and c is paused: nobody eligible remains.
        #expect(session.primaryTileID == nil && h.active.isEmpty)
        session.tiles[1].controller.play()
        await settle()
        #expect(session.primaryTileID == ids[2] && h.engines("c").last?.lastRole == .primary)
    }

    @Test func removingPrimaryReloadsFirstSurvivorOnceAsPrimary() async {
        let h = Harness()
        let session = h.makeSession()
        for key in ["a", "b", "c"] { session.add(h.request(key)) }
        await settle()
        let ids = session.tiles.map(\.id)
        session.selectAudio(tileID: ids[2])
        session.remove(tileID: ids[0])
        await settle()
        #expect(session.primaryTileID == ids[1] && session.audibleTileID == ids[2])
        #expect(h.engines("b").count == 2 && h.engines("b")[1].lastRole == .primary)
        #expect(h.engines("c").count == 1)
        #expect(h.activePrimaries.map(\.name) == ["b"] && h.nonzeroVolume.map(\.name) == ["c"])
    }

    @Test func audibleFailureMovesAudioNotPrimary() async {
        let h = Harness()
        let session = h.makeSession()
        for key in ["a", "b", "c"] { session.add(h.request(key)) }
        await settle()
        let ids = session.tiles.map(\.id)
        session.selectAudio(tileID: ids[1])
        fail(h, "b")
        await settle()
        #expect(session.audibleTileID == ids[0] && session.primaryTileID == ids[0])
        #expect(h.engines("a").count == 1 && h.engines("c").count == 1)  // no survivor reloads
        #expect(h.nonzeroVolume.map(\.name) == ["a"])

        // Audible on a non-primary survivor that fails while primary is elsewhere: primary untouched.
        session.selectAudio(tileID: ids[2])
        fail(h, "c")
        await settle()
        #expect(session.audibleTileID == ids[0] && session.primaryTileID == ids[0])
        #expect(h.engines("a").count == 1)
    }

    @Test func primaryFailureMovesBoth() async {
        let h = Harness()
        let session = h.makeSession()
        for key in ["a", "b", "c"] { session.add(h.request(key)) }
        await settle()
        let ids = session.tiles.map(\.id)
        fail(h, "a")  // a is both primary and audible
        await settle()
        #expect(session.primaryTileID == ids[1] && session.audibleTileID == ids[1])
        #expect(h.engines("b").count == 2 && h.engines("b")[1].lastRole == .primary)
        #expect(h.engines("c").count == 1)
        #expect(h.activePrimaries.map(\.name) == ["b"] && h.nonzeroVolume.map(\.name) == ["b"])
    }

    @Test func primaryFailureWithAudioElsewhereKeepsAudio() async {
        let h = Harness()
        let session = h.makeSession()
        for key in ["a", "b", "c"] { session.add(h.request(key)) }
        await settle()
        let ids = session.tiles.map(\.id)
        session.selectAudio(tileID: ids[2])
        fail(h, "a")
        await settle()
        #expect(session.primaryTileID == ids[1] && session.audibleTileID == ids[2])
        #expect(h.engines("b").count == 2 && h.engines("c").count == 1)
        #expect(h.activePrimaries.map(\.name) == ["b"] && h.nonzeroVolume.map(\.name) == ["c"])
    }

    @Test func retryAndNextOnUnavailableTileClaimNeitherAudioNorPrimary() async {
        let h = Harness()
        let session = h.makeSession()
        session.add(h.request("a", extra: ["b"]))
        await settle()
        fail(h, "a")
        await settle()
        #expect(session.audibleTileID == nil && session.primaryTileID == nil)
        h.unavailable = [PlaybackFixtures.sourceID]
        session.refreshAvailability()
        let id = session.tiles[0].id
        let loads = h.engines.count
        session.retry(tileID: id)
        #expect(session.audibleTileID == nil && session.primaryTileID == nil)
        _ = session.tryNextStream(tileID: id)
        await settle()
        #expect(session.audibleTileID == nil && session.primaryTileID == nil)
        #expect(h.engines.count == loads && h.active.isEmpty)
    }

    @Test func hiddenPrimaryRetainedAndResumed() async {
        let h = Harness()
        let session = h.makeSession()
        for key in ["a", "b", "c"] { session.add(h.request(key)) }
        await settle()
        let ids = session.tiles.map(\.id)
        session.tiles[0].controller.pause()  // primary and audio migrate to b
        await settle()
        session.tiles[0].controller.play()  // a returns as a secondary
        session.selectAudio(tileID: ids[2])
        await settle()
        #expect(session.primaryTileID == ids[1])
        session.setVisibleLimit(2)  // visible = audible c + earliest other a; primary b is hidden
        await settle()
        #expect(session.visibleTileIDs == [ids[0], ids[2]] && session.primaryTileID == ids[1])
        #expect(h.active.map(\.name).sorted() == ["a", "c"] && h.activePrimaries.isEmpty)
        let aLoads = h.engines("a").count, cLoads = h.engines("c").count
        session.setVisibleLimit(4)
        await settle()
        #expect(session.primaryTileID == ids[1] && h.engines("b").last?.lastRole == .primary)
        #expect(h.engines("a").count == aLoads && h.engines("c").count == cLoads)  // nobody displaced
        #expect(h.activePrimaries.map(\.name) == ["b"] && h.nonzeroVolume.map(\.name) == ["c"])
    }

    @Test func sameAudioSelectionAndMuteAreVolumeOnly() async {
        let h = Harness()
        let session = h.makeSession()
        for key in ["a", "b"] { session.add(h.request(key)) }
        await settle()
        let loads = h.engines.map(\.loadCount)
        let count = h.engines.count
        session.selectAudio(tileID: session.tiles[0].id)
        session.setMuted(true)
        #expect(h.nonzeroVolume.isEmpty)
        session.setMuted(false)
        #expect(h.nonzeroVolume.map(\.name) == ["a"])
        session.updateGames([:])
        session.layout = .focus
        session.add(h.request("a"))
        await settle()
        #expect(h.engines.count == count && h.engines.map(\.loadCount) == loads)
        #expect(h.engines.allSatisfy { $0.stopCount == 0 })
    }

    @Test func removingAudibleChoosesFirstRemaining() async {
        let h = Harness()
        let session = h.makeSession()
        for key in ["a", "b", "c"] { session.add(h.request(key)) }
        await settle()
        session.remove(tileID: session.tiles[0].id)
        let b = session.tiles[0].id
        #expect(session.audibleTileID == b && session.primaryTileID == b)
        #expect(h.engines("a").first?.stopCount == 1)
        await settle()
        #expect(h.active.map(\.name).sorted() == ["b", "c"])
        #expect(h.activePrimaries.map(\.name) == ["b"] && h.nonzeroVolume.map(\.name) == ["b"])
        #expect(h.engines("c").count == 1)
    }

    @Test func audibleTileFailureMovesAudioAndPrimaryToSurvivor() async {
        let h = Harness()
        let session = h.makeSession()
        for key in ["a", "b", "c"] { session.add(h.request(key)) }
        await settle()
        let a = session.tiles[0], b = session.tiles[1].id
        fail(h, "a")
        #expect(session.audibleTileID == b && session.primaryTileID == b)
        await settle()
        #expect(a.controller.status == .failed && a.controller.problem == .refused)
        #expect(h.engines("a").count == 1 && h.engines("a")[0].stopCount == 1)  // failed engine stopped once
        #expect(h.engines("b").count == 2 && h.engines("b")[0].stopCount == 1)  // only the survivor reloads
        #expect(h.engines("b")[1].lastRole == .primary && h.engines("c").count == 1)
        #expect(h.activePrimaries.map(\.name) == ["b"] && h.nonzeroVolume.map(\.name) == ["b"])
        // Retry of the failed former primary uses secondary and stays silent.
        session.retry(tileID: a.id)
        await settle()
        let retried = h.engines("a").last!
        #expect(retried.lastRole == .secondary && retried.volume == 0)
        #expect(session.audibleTileID == b && h.activePrimaries.count == 1)
    }

    @Test func failedSecondaryDoesNotChangeAudioOrPeers() async {
        let h = Harness()
        let session = h.makeSession()
        for key in ["a", "b", "c"] { session.add(h.request(key)) }
        await settle()
        let audible = session.audibleTileID
        fail(h, "b")
        await settle()
        #expect(session.audibleTileID == audible)
        #expect(h.engines("a").count == 1 && h.engines("c").count == 1)
        #expect(h.engines("b").count == 1 && h.engines("b")[0].stopCount == 1)
    }

    @Test func noEligibleSurvivorClearsBothIDsAndVolumes() async {
        let h = Harness()
        let session = h.makeSession()
        for key in ["a", "b"] { session.add(h.request(key)) }
        await settle()
        fail(h, "a")
        await settle()
        fail(h, "b")
        await settle()
        #expect(session.audibleTileID == nil && session.primaryTileID == nil)
        #expect(h.active.isEmpty)
        #expect(session.tiles.allSatisfy { $0.controller.currentVolume == 0 })
    }

    @Test func pausingAudibleMigratesAndPlayDoesNotStealAudio() async {
        let h = Harness()
        let session = h.makeSession()
        for key in ["a", "b"] { session.add(h.request(key)) }
        await settle()
        session.tiles[0].controller.pause()
        let b = session.tiles[1].id
        #expect(session.audibleTileID == b)
        await settle()
        #expect(h.activePrimaries.map(\.name) == ["b"])
        session.tiles[0].controller.play()
        await settle()
        #expect(session.audibleTileID == b)
        #expect(h.engines("a").last?.lastRole == .secondary && h.engines("a").last?.volume == 0)
        #expect(h.nonzeroVolume.map(\.name) == ["b"])
    }

    @Test func transientRecoveryKeepsSelectionAndRole() async {
        let h = Harness()
        let session = h.makeSession()
        for key in ["a", "b"] { session.add(h.request(key)) }
        await settle()
        let audible = session.audibleTileID
        h.active.first { $0.name == "a" }?.emit(.failed(.unavailable))
        await settle()
        #expect(session.audibleTileID == audible && session.primaryTileID == audible)
        #expect(h.engines("b").count == 1)
    }

    @Test func replacePreservesIDOrderAndAudioStopsOutgoingFirst() async {
        let h = Harness()
        let session = h.makeSession()
        for key in ["a", "b"] { session.add(h.request(key)) }
        await settle()
        let ids = session.tiles.map(\.id)
        h.clearTrace()
        #expect(session.replace(tileID: ids[0], with: h.request("x")))
        #expect(!session.replace(tileID: ids[0], with: h.request("b")))  // occupied by another tile
        #expect(!session.replace(tileID: UUID(), with: h.request("y")))
        #expect(session.tiles.map(\.id) == ids && session.audibleTileID == ids[0])
        await settle()
        #expect(h.index("a:stop") != nil && h.index("x:load=primary") != nil)
        if let stop = h.index("a:stop"), let load = h.index("x:load=primary") { #expect(stop < load) }
        #expect(h.activePrimaries.map(\.name) == ["x"] && h.engines("b").count == 1)

        // Replacing a secondary with selectAudio moves audio only; the primary stays on the first tile.
        #expect(session.replace(tileID: ids[1], with: h.request("y"), selectAudio: true))
        await settle()
        #expect(session.audibleTileID == ids[1] && session.primaryTileID == ids[0])
        #expect(h.activePrimaries.map(\.name) == ["x"] && h.nonzeroVolume.map(\.name) == ["y"])
    }

    @Test func nextSkipsOccupiedChannelsAndKeepsRole() async {
        let h = Harness()
        let session = h.makeSession()
        session.add(h.request("a", extra: ["b", "c"]))
        session.add(h.request("b"))
        await settle()
        let a = session.tiles[0]
        #expect(session.hasNextStream(tileID: a.id))
        h.clearTrace()
        #expect(session.tryNextStream(tileID: a.id))
        await settle()
        #expect(a.controller.currentCandidate.channel.name == "c")
        #expect(h.index("a:stop") != nil)
        if let stop = h.index("a:stop"), let load = h.index("a:load=primary") { #expect(stop < load) }
        #expect(!session.hasNextStream(tileID: a.id))
        #expect(!session.tryNextStream(tileID: a.id))
        #expect(h.activePrimaries.count == 1 && h.nonzeroVolume.count == 1)
    }

    @Test func removeWhileLoadingDropsLateSuccess() async {
        let h = Harness()
        h.behavior = .gated
        let session = h.makeSession()
        session.add(h.request("a"))
        await settle()
        let engine = h.engines[0]
        let attempt = engine.lastAttemptID
        session.remove(tileID: session.tiles[0].id)
        engine.releaseGate()
        await settle()
        #expect(session.tiles.isEmpty && session.audibleTileID == nil)
        #expect(engine.stopCount == 1)
        #expect(attempt != nil && h.active.isEmpty)
    }

    // MARK: Visibility and metadata

    @Test func fourToTwoKeepsAssignmentsAndStopsHidden() async {
        let h = Harness()
        let session = h.makeSession()
        for key in ["a", "b", "c", "d"] { session.add(h.request(key)) }
        session.selectAudio(tileID: session.tiles[2].id)
        await settle()
        let ids = session.tiles.map(\.id)
        session.setVisibleLimit(2)
        #expect(session.tiles.map(\.id) == ids)
        #expect(session.visibleTileIDs == [ids[0], ids[2]])  // earliest other + audible, in session order
        #expect(h.active.map(\.name).sorted() == ["a", "c"])
        await settle()
        #expect(h.active.count == 2 && h.activePrimaries.map(\.name) == ["a"] && h.nonzeroVolume.map(\.name) == ["c"])

        session.setVisibleLimit(4)
        await settle()
        #expect(h.active.count == 4)
        #expect(h.engines("b").count == 2 && h.engines("d").count == 2)  // each restarted once
        #expect(h.engines("a").count == 1 || h.engines("a").count == 2)
        #expect(h.activePrimaries.count == 1 && h.nonzeroVolume.count == 1)
    }

    @Test func hiddenAudioSelectionSwapsVisiblePairWithinTwoEngines() async {
        let h = Harness()
        let session = h.makeSession(limit: 2)
        session.add(h.request("a"))
        session.add(h.request("b"))
        session.setVisibleLimit(4)
        session.add(h.request("c"))
        session.setVisibleLimit(2)
        await settle()
        h.clearTrace()
        let c = session.tiles[2].id
        session.selectAudio(tileID: c)
        #expect(session.visibleTileIDs == [session.tiles[0].id, c])
        #expect(h.active.count <= 2)
        await settle()
        #expect(h.active.map(\.name).sorted() == ["a", "c"])
        #expect(h.activePrimaries.map(\.name) == ["a"] && h.nonzeroVolume.map(\.name) == ["c"])
        if let stopB = h.index("b:stop"), let loadC = h.index("c:load=secondary") { #expect(stopB < loadC) }
    }

    @Test func leavingAndReenteringPreservesPauseAndTerminalIntent() async {
        let h = Harness()
        let session = h.makeSession()
        for key in ["a", "b", "c"] { session.add(h.request(key)) }
        await settle()
        session.tiles[1].controller.pause()
        fail(h, "c")
        await settle()
        session.setActive(false)
        #expect(h.active.isEmpty)
        session.setActive(true)
        await settle()
        #expect(!session.tiles[1].controller.wantsToPlay && session.tiles[2].controller.status == .failed)
        #expect(h.active.map(\.name) == ["a"])
        #expect(session.audibleTileID == session.tiles[0].id)
    }

    @Test func stopAllStopsEveryEngineBeforeClearing() async {
        let h = Harness()
        let session = h.makeSession()
        for key in ["a", "b", "c"] { session.add(h.request(key)) }
        await settle()
        session.stopAll()
        #expect(h.engines.allSatisfy { $0.stopCount == 1 })
        #expect(session.tiles.isEmpty && session.audibleTileID == nil && session.visibleTileIDs.isEmpty)
    }

    @Test func gameUpdatesRetainSnapshotsAndNeverReload() async {
        let h = Harness()
        let session = h.makeSession()
        session.add(h.request("a"))
        session.add(h.request("b"))
        await settle()
        let count = h.engines.count
        let first = session.tiles[0].game
        #expect(first?.home.score == nil)
        let updated = PlaybackFixtures.game(id: "a", homeScore: "7")
        session.updateGames(["a": updated])
        #expect(session.tiles[0].game?.home.score == "7")
        session.updateGames([:])  // aged out of the feed: last Game retained
        #expect(session.tiles[0].game?.home.score == "7")
        #expect(session.tiles[1].game?.home.score == nil)
        session.updateGames(["a": PlaybackFixtures.game(id: "a")])  // missing score stays nil
        #expect(session.tiles[0].game?.home.score == nil)
        await settle()
        #expect(h.engines.count == count && h.engines.allSatisfy { $0.stopCount == 0 })
    }

    // MARK: Source availability

    @Test func unavailableSourceIsNeverSelectedOrLoadedAndReturnsLater() async {
        let h = Harness()
        h.unavailable = [Harness.otherSource]
        let session = h.makeSession()
        session.add(h.request("a", source: Harness.otherSource))
        await settle()
        #expect(session.audibleTileID == nil && h.engines.isEmpty)
        session.add(h.request("b"))
        await settle()
        #expect(session.audibleTileID == session.tiles[1].id)
        #expect(h.engines("a").isEmpty)
        session.selectAudio(tileID: session.tiles[0].id)
        #expect(session.audibleTileID == session.tiles[1].id)

        // Availability returns: the tile loads as secondary without stealing audio.
        h.unavailable = []
        session.refreshAvailability()
        await settle()
        #expect(session.audibleTileID == session.tiles[1].id)
        #expect(h.engines("a").count == 1 && h.engines("a")[0].lastRole == .secondary && h.engines("a")[0].volume == 0)
        #expect(h.engines("b").count == 1)

        // The audible tile's source disappears: audio and primary migrate; its engine stops.
        h.unavailable = [PlaybackFixtures.sourceID]
        session.refreshAvailability()
        await settle()
        #expect(session.audibleTileID == session.tiles[0].id && session.primaryTileID == session.audibleTileID)
        #expect(h.engines("b")[0].stopCount == 1)
        #expect(h.activePrimaries.map(\.name) == ["a"] && h.nonzeroVolume.map(\.name) == ["a"])
        h.unavailable = [PlaybackFixtures.sourceID, Harness.otherSource]
        session.refreshAvailability()
        #expect(session.audibleTileID == nil && h.active.isEmpty)
    }

    // MARK: Direct controller access

    @Test func directControllerCommandsCannotBypassSession() async {
        let h = Harness()
        let session = h.makeSession(active: false)
        for key in ["a", "b", "c"] { session.add(h.request(key)) }
        session.setVisibleLimit(2)
        let hidden = session.tiles[2].controller
        let audible = session.tiles[0].controller
        hidden.start(role: .primary)
        hidden.resume(role: .primary)
        hidden.setVolume(1)
        audible.start(role: .primary)
        await settle()
        #expect(h.engines.isEmpty)  // inactive: nothing loads
        #expect(hidden.currentVolume == 0)
        // Inactive Retry/Next/Play also never load.
        hidden.retry()
        #expect(!hidden.tryNextStream())
        audible.retry()
        await settle()
        #expect(h.engines.isEmpty)

        session.setActive(true)
        await settle()
        let loads = h.engines.count
        hidden.start(role: .primary)
        hidden.retry()
        audible.setVolume(0)
        session.tiles[1].controller.setVolume(1)
        audible.stop()
        audible.suspend()
        session.tiles[1].controller.resume(role: .primary)
        await settle()
        #expect(h.engines.count == loads && h.active.count == 2)
        #expect(audible.currentVolume == 1 && session.tiles[1].controller.currentVolume == 0)
        #expect(h.nonzeroVolume.map(\.name) == ["a"] && h.activePrimaries.map(\.name) == ["a"])
    }

    @Test func hiddenFormerPrimaryDoesNotKeepStaleRole() async {
        let h = Harness()
        let session = h.makeSession(limit: 4)
        for key in ["a", "b", "c"] { session.add(h.request(key)) }
        session.setVisibleLimit(2)
        session.selectAudio(tileID: session.tiles[1].id)
        await settle()
        session.selectAudio(tileID: session.tiles[2].id)  // b becomes hidden, wanted, former primary
        await settle()
        let b = session.tiles[1].controller
        #expect(!session.visibleTileIDs.contains(session.tiles[1].id))
        #expect(b.activeRole == .secondary && !b.isLoaded)
        let loads = h.engines.count
        b.retry()
        #expect(!b.tryNextStream())
        await settle()
        #expect(h.engines.count == loads && h.active.map(\.name).sorted() == ["a", "c"])
    }

    @Test func visibleRetryUsesCurrentDesiredRole() async {
        let h = Harness()
        let session = h.makeSession()
        for key in ["a", "b"] { session.add(h.request(key)) }
        await settle()
        fail(h, "b")
        await settle()
        session.tiles[1].controller.retry()  // direct Retry on a visible, permitted tile
        await settle()
        #expect(h.engines("b").last?.lastRole == .secondary && h.engines("b").last?.volume == 0)
        #expect(h.activePrimaries.map(\.name) == ["a"])
    }

    // MARK: Rapid transitions

    @Test func rapidInterleavedTransitionsKeepOrderingAndDriverCounts() async {
        let h = Harness()
        let session = h.makeSession()
        for key in ["a", "b", "c", "d"] { session.add(h.request(key)) }
        await settle()

        func checkNow() {
            #expect(h.active.count <= session.visibleLimit)
            #expect(h.activePrimaries.count <= 1 && h.nonzeroVolume.count <= 1)
        }
        // Replays the shared trace: never two active primaries or two nonzero active volumes at any event.
        func replay() {
            var role: [String: String] = [:], volume: [String: Float] = [:], live = Set<String>()
            for event in h.trace {
                let parts = event.split(separator: ":", maxSplits: 1).map(String.init)
                let name = parts[0], what = parts[1]
                if what == "stop" { live.remove(name); role[name] = nil }
                else if what.hasPrefix("vol=") { volume[name] = Float(what.dropFirst(4)) }
                else if what.hasPrefix("load=") { role[name] = String(what.dropFirst(5)); live.insert(name) }
                #expect(live.filter { role[$0] == "primary" }.count <= 1)
                #expect(live.filter { (volume[$0] ?? 0) != 0 }.count <= 1)
            }
        }

        let ids = session.tiles.map(\.id)
        h.clearTrace()
        session.selectAudio(tileID: ids[2]); checkNow()
        session.selectAudio(tileID: ids[3]); checkNow()
        session.setVisibleLimit(2); checkNow()
        fail(h, "d"); checkNow()
        session.selectAudio(tileID: ids[1]); checkNow()
        await settle(); checkNow()
        session.setVisibleLimit(4); checkNow()
        fail(h, "b"); checkNow()
        session.remove(tileID: ids[0]); checkNow()
        session.add(h.request("e")); checkNow()
        session.setVisibleLimit(2); checkNow()
        await settle(); checkNow()
        session.setVisibleLimit(4)
        await settle()
        replay()
        #expect(h.active.count <= 4 && h.activePrimaries.count <= 1 && h.nonzeroVolume.count <= 1)
        let wantedEligible = session.tiles.filter { $0.controller.wantsToPlay && !$0.controller.isTerminal }
        #expect(session.audibleTileID == wantedEligible.first?.id)
        #expect(h.active.count == wantedEligible.count)
        // Every engine that was ever created is either stopped exactly once or the single live one for its tile.
        #expect(h.engines.allSatisfy { $0.stopCount <= 1 })
        // Stops precede the loads they make room for: no load happens while 5 engines are live.
        var live = 0, peak = 0
        for event in h.trace {
            if event.hasSuffix(":stop") { live -= 1 } else if event.contains(":load=") { live += 1; peak = max(peak, live) }
        }
        #expect(peak <= 4)
    }

    @Test func directPlayOnDeniedManagedTileChangesNothing() async {
        let h = Harness()
        h.unavailable = []
        let session = h.makeSession(limit: 4)
        for key in ["a", "b", "c"] { session.add(h.request(key)) }
        session.add(h.request("u", source: Harness.otherSource))
        await settle()
        // Pause three tiles (intent withdrawn through the permitted path).
        for tile in session.tiles { tile.controller.pause() }
        await settle()
        let plays = h.engines.map(\.playCount)
        let count = h.engines.count

        // Hidden: limit 2 leaves tiles beyond the visible pair hidden.
        session.setVisibleLimit(2)
        let hidden = session.tiles.first { !session.visibleTileIDs.contains($0.id) }!.controller
        hidden.play()
        #expect(!hidden.wantsToPlay)

        // Ineligible source.
        h.unavailable = [Harness.otherSource]
        session.setVisibleLimit(4)
        session.refreshAvailability()
        let blocked = session.tiles[3].controller
        blocked.play()
        #expect(!blocked.wantsToPlay)

        // Inactive session.
        session.setActive(false)
        let inactive = session.tiles[0].controller
        inactive.play()
        #expect(!inactive.wantsToPlay)
        await settle()
        #expect(h.engines.count == count && h.engines.map(\.playCount) == plays && h.active.isEmpty)

        // Permitted again: Play works through the session.
        h.unavailable = []
        session.setActive(true)
        inactive.play()
        await settle()
        #expect(inactive.wantsToPlay && h.active.contains { $0.name == "a" })
    }
}
