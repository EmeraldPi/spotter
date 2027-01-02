import CoreGraphics
import Foundation
import Playback
import Testing
@testable import SpotterTV

/// The TV tile buttons: Unmute moves audio by volume alone and Pin also makes the tile big; neither touches an engine.
/// Fakes supply what remote tests cannot: engine volumes, the stable primary and the absence of any load or stop.
@MainActor @Suite struct TVMultiviewCommandsTests {
    typealias F = PlaybackAppFixtures

    private struct Pair {
        let env: PlaybackEnv
        let first: UUID
        let second: UUID
        let e1: FakePlaybackEngine
        let e2: FakePlaybackEngine
    }

    /// Two tiles on the Multiview tab under the TV limit, each with its own fake engine.
    private func pair() async throws -> Pair {
        let env = PlaybackEnv(); env.ready()
        env.context(.multiview, limit: MultiviewViewport.televisionLimit)
        for key in ["m1", "m2"] {
            await env.coordinator.addToMultiview(F.request(key))
            await settle()
            env.context(.multiview, limit: MultiviewViewport.televisionLimit)
        }
        let tiles = env.coordinator.multiview.tiles
        try #require(tiles.count == 2)
        func engine(_ tile: MultiviewTile) throws -> FakePlaybackEngine {
            let channel = tile.controller.currentCandidate.channel.id.rawValue
            return try #require(env.hub.engines.first { $0.loadedChannel == channel })
        }
        return Pair(env: env, first: tiles[0].id, second: tiles[1].id, e1: try engine(tiles[0]), e2: try engine(tiles[1]))
    }

    @Test(arguments: [TVTileAction.unmute, .pin])
    func unmuteAndPinMoveAudioByVolumeOnly(action: TVTileAction) async throws {
        let p = try await pair()
        let session = p.env.coordinator.multiview
        session.layout = .side
        let primaryBefore = session.primaryTileID
        let controllers = session.tiles.map { ObjectIdentifier($0.controller) }
        let logBefore = p.env.hub.log
        let enginesBefore = p.env.hub.engines.count
        await action.perform(tileID: p.second, coordinator: p.env.coordinator)
        await settle()
        #expect(session.audibleTileID == p.second)
        #expect(session.pinnedTileID == (action == .pin ? p.second : p.first))
        #expect(session.primaryTileID == primaryBefore)
        #expect(p.env.hub.engines.count == enginesBefore)
        let added = p.env.hub.log.dropFirst(logBefore.count)
        #expect(added.allSatisfy { !$0.contains("load") && !$0.contains("stop") }, "unexpected engine churn: \(Array(added))")
        #expect(session.tiles.map { ObjectIdentifier($0.controller) } == controllers)
        #expect(p.e1.volume == 0)
        #expect(p.e2.volume == 1)
    }

    @Test func unmuteOnTheAudibleTileIsANoOp() async throws {
        let p = try await pair()
        let logBefore = p.env.hub.log
        await TVTileAction.unmute.perform(tileID: p.first, coordinator: p.env.coordinator)
        await settle()
        #expect(p.env.hub.log == logBefore)
        #expect(p.env.coordinator.multiview.audibleTileID == p.first)
        #expect(p.e1.volume == 1)
        #expect(p.e2.volume == 0)
    }

    @Test func replaceOpensThePickerAndCloseRemovesOnlyThatTile() async throws {
        let p = try await pair()
        let session = p.env.coordinator.multiview
        await TVTileAction.replace.perform(tileID: p.first, coordinator: p.env.coordinator)
        #expect(p.env.coordinator.pendingSwapTileID == p.first)
        await TVTileAction.close.perform(tileID: p.second, coordinator: p.env.coordinator)
        await settle()
        #expect(session.tiles.map(\.id) == [p.first])
        #expect(session.tile(id: p.first)?.controller.isLoaded == true)
        #expect(p.env.hub.liveCount == 1)
    }

    @Test func buttonsFollowTileStateAndLayout() {
        func actions(
            _ status: PlaybackStatus, start: Bool = true, next: Bool = true, _ layout: MultiviewLayout = .grid
        ) -> [TVTileAction] {
            TVTileAction.actions(status: status, canStartCurrentCandidate: start, hasNextStream: next, layout: layout)
        }
        #expect(actions(.playing) == [.unmute, .replace, .close])
        #expect(actions(.loading, .focus) == [.pin, .unmute, .replace, .close])
        #expect(actions(.playing, .side) == [.pin, .unmute, .replace, .close])
        #expect(actions(.failed, .side) == [.retry, .tryNext, .replace, .close])
        #expect(actions(.failed, start: false) == [.tryNext, .replace, .close])
        #expect(actions(.failed, next: false) == [.retry, .replace, .close])
    }

    @Test func pinAndUnmuteDimWhereTheyAlreadyApply() {
        func dimmed(_ action: TVTileAction, audible: Bool = false, pinned: Bool = false, playable: Bool = true) -> Bool {
            action.isDimmed(isAudible: audible, isPinned: pinned, isPlayable: playable)
        }
        #expect(dimmed(.unmute, audible: true) && dimmed(.unmute, playable: false) && !dimmed(.unmute, pinned: true))
        #expect(dimmed(.pin, pinned: true) && !dimmed(.pin, audible: true))
        #expect(!dimmed(.replace, audible: true, pinned: true) && !dimmed(.close, audible: true, pinned: true))
    }

    @Test func focusReturnsToWhereItWas() {
        let a = UUID(), b = UUID()
        func restored(_ last: TVMultiviewFocus?) -> TVMultiviewFocus? {
            .restored(last, tileIDs: [a, b]) { _ in [.unmute, .replace, .close] }
        }
        #expect(restored(.tile(b, .unmute)) == .tile(b, .unmute))
        #expect(restored(.layout) == .layout)
        // Gone since: the button (the tile failed, or the layout changed), the tile, or nothing focused yet.
        #expect(restored(.tile(b, .pin)) == .tile(b, .replace))
        #expect(restored(.tile(UUID(), .close)) == .tile(a, .replace))
        #expect(restored(nil) == .tile(a, .replace))
    }

    @Test func closingATileMovesFocusToItsNeighbour() {
        let ids = [UUID(), UUID(), UUID()]
        #expect(TVMultiviewFocus.afterClosing(ids[0], tileIDs: ids) == .tile(ids[1], .close))
        #expect(TVMultiviewFocus.afterClosing(ids[2], tileIDs: ids) == .tile(ids[1], .close))
        #expect(TVMultiviewFocus.afterClosing(ids[0], tileIDs: [ids[0]]) == nil)
    }

    @Test func leftAndRightCrossBetweenCornerTiles() {
        let big = UUID(), small = UUID()
        func crossing(from id: UUID, tileIDs: [UUID]) -> TVMultiviewFocus? {
            .acrossCorner(from: id, pinned: big, tileIDs: tileIDs) { id in
                id == big ? [.pin, .unmute, .replace, .close] : [.retry, .replace, .close]
            }
        }
        for ids in [[big, small], [small, big]] {
            #expect(crossing(from: big, tileIDs: ids) == .crossing(small, .retry))
            #expect(crossing(from: small, tileIDs: ids) == .crossing(big, .close))
        }
        #expect(crossing(from: big, tileIDs: [big]) == nil)
        // The tile focus is heading for shows its controls right away.
        #expect(TVMultiviewFocus.crossing(small, .retry).tileID == small)
    }

    @Test func onlyAPairOfOverlappingTilesNeedsCrossing() {
        for layout in [MultiviewLayout.focus, .side] {
            #expect((1...4).filter { TVMultiviewFocus.needsCrossing(layout: layout, tileCount: $0) } == [2])
        }
        #expect(!TVMultiviewFocus.needsCrossing(layout: .grid, tileCount: 2))
    }

    @Test func controlsAlsoTimeOutWhileFocusIsOnTheTabBar() {
        #expect(TVMultiviewFocus.startsQuietWindow(isPresenting: false, chromeVisible: true))
        #expect(!TVMultiviewFocus.startsQuietWindow(isPresenting: true, chromeVisible: true))
        #expect(!TVMultiviewFocus.startsQuietWindow(isPresenting: false, chromeVisible: false))
    }

    @Test func sideLayoutStacksTheOthersBesideThePinnedTile() {
        let size = CGSize(width: 1920, height: 800)
        for count in 3...4 {
            let frames = TVMultiviewSideLayout.frames(count: count, pinned: 1, in: size)
            let big = frames[1]
            let small = frames.enumerated().filter { $0.offset != 1 }.map(\.element)
            #expect(frames.count == count)
            #expect(frames.allSatisfy { CGRect(origin: .zero, size: size).insetBy(dx: -0.01, dy: -0.01).contains($0) })
            #expect(frames.allSatisfy { abs($0.width / $0.height - 16.0 / 9) < 0.001 })
            #expect(small.allSatisfy { $0.minX > big.maxX && $0.width < big.width })
            #expect(zip(small, small.dropFirst()).allSatisfy { $1.minY > $0.maxY })
        }
    }

    @Test(arguments: [CGSize(width: 1840, height: 800), CGSize(width: 1872, height: 1032)])
    func sideLayoutWithTwoOverlapsTheBigTilesCorner(size: CGSize) {
        let frames = TVMultiviewSideLayout.frames(count: 2, pinned: 1, in: size)
        let small = frames[0], big = frames[1]
        #expect(frames.allSatisfy { CGRect(origin: .zero, size: size).insetBy(dx: -0.01, dy: -0.01).contains($0) })
        #expect(frames.allSatisfy { abs($0.width / $0.height - 16.0 / 9) < 0.001 })
        #expect(small.width < big.width / 2)
        // Over the bottom-right corner only, sticking out past both edges.
        #expect(small.minX < big.maxX && small.minX > big.midX && small.maxX > big.maxX)
        #expect(small.minY < big.maxY && small.minY > big.midY && small.maxY > big.maxY)
        // The pair is centred.
        let pair = small.union(big)
        #expect(abs(pair.midX - size.width / 2) < 0.01 && abs(pair.midY - size.height / 2) < 0.01)
    }

    @Test func featuredRowSitsAtTheTrailingEdge() {
        let frames = MultiviewFeaturedLayout.frames(
            count: 3, pinned: 0, in: CGSize(width: 1920, height: 1080), alignsTrailing: true)
        #expect(abs(frames[0].maxX - MultiviewFeaturedLayout.inset - frames[2].maxX) < 0.01)
        #expect(frames[1].maxX < frames[2].minX && frames[1].minX > frames[0].midX - frames[1].width)
    }
}
