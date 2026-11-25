import Playback
import SwiftUI
import Testing
@testable import SpotterTV

/// Menu on the Siri Remote ends in the presented binding's nil set. Each dismissal is ID-scoped, so a stale one
/// can never close a newer player or a newer chooser (review 5).
@MainActor @Suite struct TVMenuDismissalTests {
    typealias F = PlaybackAppFixtures

    @Test func menuOnThePlayerClosesOnlyThePresentedPlayer() async throws {
        let env = PlaybackEnv(); env.ready()
        await env.coordinator.play(F.request("a"))
        await settle()
        let player = try #require(env.coordinator.singlePlayer)
        let binding = PlayerPresentation.binding(coordinator: env.coordinator)
        #expect(binding.wrappedValue === player)
        binding.wrappedValue = nil
        #expect(env.coordinator.singlePlayer == nil)
        #expect(env.hub.liveCount == 0)
        #expect(player.status == .idle)
    }

    @Test func staleMenuDismissalNeverClosesANewerPlayer() async throws {
        let env = PlaybackEnv(); env.ready()
        await env.coordinator.play(F.request("a"))
        await settle()
        let staleBinding = PlayerPresentation.binding(coordinator: env.coordinator)  // captures A's ID
        await env.coordinator.play(F.request("b"))
        await settle()
        let newer = try #require(env.coordinator.singlePlayer)
        staleBinding.wrappedValue = nil  // Menu on A arrives after B replaced it
        #expect(env.coordinator.singlePlayer === newer)
        #expect(env.hub.liveCount == 1)
        #expect(newer.isLoaded)
    }

    /// The hosted half of the chooser-over-player contract (D13). The remote Menu test (innermost chooser only, Cancel
    /// reachable, background focus excluded) and the ID-scoped TV swap dismissal belong to Task 10.
    @Test func menuOnTheChooserOverThePlayerCancelsOnlyTheAddition() async throws {
        let env = PlaybackEnv(); env.ready()
        env.context(.multiview, limit: MultiviewViewport.televisionLimit)
        for key in ["m1", "m2", "m3", "m4"] {
            await env.coordinator.addToMultiview(F.request(key))
            await settle()
            env.context(.multiview, limit: MultiviewViewport.televisionLimit)
        }
        env.context(.games, limit: MultiviewViewport.televisionLimit)
        await env.coordinator.play(F.request("p"))
        await settle()
        let player = try #require(env.coordinator.singlePlayer)
        await env.coordinator.addToMultiview(F.request("q"), fromSingleID: player.id)
        let addition = try #require(env.coordinator.pendingAddition)
        let enginesBefore = env.hub.engines.count
        let loadsBefore = env.hub.engines.map(\.loadCount)

        let binding = MultiviewPresentation.admission(coordinator: env.coordinator, presenter: .player)
        #expect(binding.wrappedValue?.id == addition.id)
        binding.wrappedValue = nil  // Menu on the chooser

        #expect(env.coordinator.pendingAddition == nil)
        #expect(env.coordinator.singlePlayer === player)  // the same loaded player, by identity
        #expect(player.isLoaded)
        #expect(env.coordinator.multiview.tiles.count == 4)
        #expect(env.hub.engines.count == enginesBefore)
        #expect(env.hub.engines.map(\.loadCount) == loadsBefore)  // no reload of anything
    }
}
