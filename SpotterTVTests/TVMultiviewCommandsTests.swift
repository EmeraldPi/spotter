import Foundation
import Playback
import Testing
@testable import SpotterTV

/// Click-to-select audio on TV (owner decision): focus only highlights; a click moves audio by volume alone.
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

    @Test func focusChangeOnlyHighlights() async throws {
        let p = try await pair()
        let commands = TVMultiviewCommands()
        let logBefore = p.env.hub.log
        let enginesBefore = p.env.hub.engines.count
        commands.focusChanged(to: p.second)
        #expect(commands.highlightedTileID == p.second)
        #expect(p.env.coordinator.multiview.audibleTileID == p.first)
        #expect(p.env.hub.log == logBefore)
        #expect(p.env.hub.engines.count == enginesBefore)
        #expect(p.e1.volume == 1)
        #expect(p.e2.volume == 0)
    }

    @Test func clickMovesAudioByVolumeOnly() async throws {
        let p = try await pair()
        let commands = TVMultiviewCommands()
        let session = p.env.coordinator.multiview
        let primaryBefore = session.primaryTileID
        let controllers = session.tiles.map { ObjectIdentifier($0.controller) }
        let logBefore = p.env.hub.log
        let enginesBefore = p.env.hub.engines.count
        await commands.click(tileID: p.second, coordinator: p.env.coordinator)
        await settle()
        #expect(session.audibleTileID == p.second)
        #expect(session.primaryTileID == primaryBefore)
        #expect(primaryBefore == p.first)
        #expect(p.env.hub.engines.count == enginesBefore)
        let added = p.env.hub.log.dropFirst(logBefore.count)
        #expect(added.allSatisfy { !$0.contains("load") && !$0.contains("stop") }, "unexpected engine churn: \(Array(added))")
        #expect(session.tiles.map { ObjectIdentifier($0.controller) } == controllers)
        #expect(p.e1.volume == 0)
        #expect(p.e2.volume == 1)
        #expect(p.env.hub.liveCount == 2)
    }

    @Test func clickOnTheAudibleTileIsANoOp() async throws {
        let p = try await pair()
        let commands = TVMultiviewCommands()
        let logBefore = p.env.hub.log
        await commands.click(tileID: p.first, coordinator: p.env.coordinator)
        await settle()
        #expect(p.env.hub.log == logBefore)
        #expect(p.env.coordinator.multiview.audibleTileID == p.first)
        #expect(p.e1.volume == 1)
        #expect(p.e2.volume == 0)
    }

    @Test func removingTheHighlightedTileLeavesASaneState() async throws {
        let p = try await pair()
        let commands = TVMultiviewCommands()
        let session = p.env.coordinator.multiview
        commands.focusChanged(to: p.second)
        await commands.perform(.remove, tileID: p.second, coordinator: p.env.coordinator)
        await settle()
        commands.reconcile(tileIDs: session.tiles.map(\.id))
        #expect(session.tiles.count == 1)
        #expect(commands.highlightedTileID == nil)
        #expect(session.audibleTileID == p.first)
        #expect(session.tile(id: p.first)?.controller.isLoaded == true)
        #expect(p.env.hub.liveCount == 1)
    }

    @Test func reconcileKeepsAHighlightWhoseTileSurvives() async throws {
        let p = try await pair()
        let commands = TVMultiviewCommands()
        commands.focusChanged(to: p.first)
        commands.reconcile(tileIDs: [p.first, p.second])
        #expect(commands.highlightedTileID == p.first)
        commands.focusChanged(to: nil)
        #expect(commands.highlightedTileID == nil)
    }

    @Test func menuItemsFollowTileState() {
        typealias Item = TVTileMenuItem
        #expect(Item.items(status: .playing, canStartCurrentCandidate: true, hasNextStream: true) == [.swapStream, .remove])
        #expect(Item.items(status: .failed, canStartCurrentCandidate: true, hasNextStream: true)
            == [.retry, .tryNextStream, .swapStream, .remove])
        #expect(Item.items(status: .failed, canStartCurrentCandidate: true, hasNextStream: false)
            == [.retry, .swapStream, .remove])
        #expect(Item.items(status: .failed, canStartCurrentCandidate: false, hasNextStream: true)
            == [.tryNextStream, .swapStream, .remove])
        #expect(Item.items(status: .failed, canStartCurrentCandidate: false, hasNextStream: false) == [.swapStream, .remove])
        #expect(Item.items(status: .loading, canStartCurrentCandidate: true, hasNextStream: true) == [.swapStream, .remove])
        #expect(Item.retry.title == "Retry")
        #expect(Item.tryNextStream.title == "Try next stream")
        #expect(Item.swapStream.title == "Swap Stream")
        #expect(Item.remove.title == "Remove")
        #expect(Item.remove.isDestructive)
        #expect([Item.retry, .tryNextStream, .swapStream].allSatisfy { !$0.isDestructive })
        #expect(Item.retry.systemImage == "arrow.clockwise")
        #expect(Item.tryNextStream.systemImage == "forward.end")
        #expect(Item.swapStream.systemImage == "arrow.left.arrow.right")
        #expect(Item.remove.systemImage == "xmark")
    }

    @Test func performRoutesRemoveAndSwap() async throws {
        let p = try await pair()
        let commands = TVMultiviewCommands()
        await commands.perform(.swapStream, tileID: p.first, coordinator: p.env.coordinator)
        #expect(p.env.coordinator.pendingSwapTileID == p.first)
        await commands.perform(.remove, tileID: p.second, coordinator: p.env.coordinator)
        #expect(p.env.coordinator.multiview.tiles.count == 1)
    }
}
