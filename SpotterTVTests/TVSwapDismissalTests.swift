import Foundation
import Playback
import SwiftUI
import Testing
@testable import SpotterTV

/// The TV swap picker's dismissal is ID-scoped (review 5): a stale dismissal of A never clears a newer B, and a presented
/// dismissal clears only its own request without touching a tile, the audio selection or an engine. `MultiviewPresentation.swap`
/// (whose nil setter clears unconditionally) is never used on TV; the slice gate greps for it.
@MainActor @Suite struct TVSwapDismissalTests {
    typealias F = PlaybackAppFixtures

    private func twoTiles() async throws -> (env: PlaybackEnv, a: UUID, b: UUID) {
        let env = PlaybackEnv(); env.ready()
        env.context(.multiview, limit: MultiviewViewport.televisionLimit)
        for key in ["m1", "m2"] {
            await env.coordinator.addToMultiview(F.request(key))
            await settle()
            env.context(.multiview, limit: MultiviewViewport.televisionLimit)
        }
        let tiles = env.coordinator.multiview.tiles
        try #require(tiles.count == 2)
        return (env, tiles[0].id, tiles[1].id)
    }

    @Test func shouldClearOnlyForThePresentedTile() {
        let a = UUID(), b = UUID()
        #expect(TVSwapDismissal.shouldClear(pending: b, dismissedTileID: a) == false)
        #expect(TVSwapDismissal.shouldClear(pending: b, dismissedTileID: b))
        #expect(TVSwapDismissal.shouldClear(pending: nil, dismissedTileID: a) == false)
    }

    @Test func staleSwapDismissalNeverClearsNewerPicker() async throws {
        let (env, a, b) = try await twoTiles()
        env.coordinator.requestSwap(tileID: a)
        let stale = TVSwapDismissal.binding(coordinator: env.coordinator)  // captures A
        #expect(stale.wrappedValue?.tileID == a)
        env.coordinator.requestSwap(tileID: b)  // B opens
        stale.wrappedValue = nil  // Menu on A arrives late
        #expect(env.coordinator.pendingSwapTileID == b)
        // The current binding for B still clears it.
        let current = TVSwapDismissal.binding(coordinator: env.coordinator)
        #expect(current.wrappedValue?.tileID == b)
        current.wrappedValue = nil
        #expect(env.coordinator.pendingSwapTileID == nil)
    }

    @Test func presentedSwapDismissalClearsItAndTouchesNoEngine() async throws {
        let (env, a, b) = try await twoTiles()
        let session = env.coordinator.multiview
        let idsBefore = session.tiles.map(\.id)
        let audibleBefore = session.audibleTileID
        let logBefore = env.hub.log
        env.coordinator.requestSwap(tileID: b)
        let binding = TVSwapDismissal.binding(coordinator: env.coordinator)
        #expect(binding.wrappedValue?.tileID == b)
        binding.wrappedValue = nil
        #expect(env.coordinator.pendingSwapTileID == nil)
        #expect(session.tiles.map(\.id) == idsBefore)
        #expect(idsBefore == [a, b])
        #expect(session.audibleTileID == audibleBefore)
        #expect(env.hub.log == logBefore)
    }

    @Test func aNonNilSetNeverClears() async throws {
        let (env, a, _) = try await twoTiles()
        env.coordinator.requestSwap(tileID: a)
        let binding = TVSwapDismissal.binding(coordinator: env.coordinator)
        binding.wrappedValue = MultiviewPickerRoute(tileID: a)
        #expect(env.coordinator.pendingSwapTileID == a)
    }
}
