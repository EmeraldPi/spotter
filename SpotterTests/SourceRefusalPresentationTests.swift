import Foundation
import Playback
import SpotterModels
import Testing
@testable import Spotter

@MainActor
@Suite(.timeLimit(.minutes(1))) struct SourceRefusalPresentationTests {
    typealias F = PlaybackAppFixtures

    private func env(validation: Bool = false, sources: Set<SourceID> = [F.sourceA]) -> PlaybackEnv {
        let env = PlaybackEnv(requiresValidation: validation)
        env.coordinator.restrictSources(to: sources)
        return env
    }

    @Test func refusedDisabledSourcePresentsAndAcknowledgeClears() async {
        let env = env()
        env.context(.search)
        await env.coordinator.play(F.request("c1", source: F.sourceB))
        let message = PlaybackProblem.sourceUnavailable.message
        #expect(env.coordinator.sourceRefusalMessage == message)
        let binding = SourceRefusalPresentation.isPresented(coordinator: env.coordinator)
        #expect(binding.wrappedValue)
        #expect(env.coordinator.singlePlayer == nil)
        binding.wrappedValue = false
        #expect(env.coordinator.problem == nil)
        #expect(env.coordinator.sourceRefusalMessage == nil)
    }

    @Test func disablingAPlayingSourceRaisesNoRefusalAlert() async {
        let env = env()
        env.context(.search)
        await env.coordinator.play(F.request("c1"))
        await settle()
        env.coordinator.restrictSources(to: [])
        #expect(env.coordinator.problem != .sourceUnavailable)
        #expect(env.coordinator.sourceRefusalMessage == nil)
    }

    @Test func disablingAMultiviewOnlySourceRaisesNoRefusalAlert() async {
        let env = env()
        env.context(.multiview)
        await env.coordinator.addToMultiview(F.request("c1"))
        await settle()
        #expect(env.coordinator.singlePlayer == nil)
        env.coordinator.restrictSources(to: [])
        #expect(env.coordinator.problem != .sourceUnavailable)
        #expect(env.coordinator.sourceRefusalMessage == nil)
    }

    @Test func acknowledgeIsNoOpWithoutRefusal() {
        let env = PlaybackEnv()
        env.coordinator.acknowledgeSourceRefusal()
        #expect(env.coordinator.problem == nil)
    }

    @Test func addToMultiviewWithDisabledSourceIsRefusedVisibly() async {
        let env = env()
        env.context(.multiview)
        await env.coordinator.addToMultiview(F.request("c1", source: F.sourceB))
        #expect(env.coordinator.problem == .sourceUnavailable)
        #expect(env.coordinator.sourceRefusalMessage == PlaybackProblem.sourceUnavailable.message)
        #expect(env.coordinator.multiview.tiles.isEmpty)
        #expect(env.coordinator.pendingAddition == nil)
        #expect(env.hub.engines.isEmpty)
    }

    @Test func addToMultiviewRefusalPrecedesForegroundCheck() async {
        let env = env()
        env.context(.multiview, .background)
        await env.coordinator.addToMultiview(F.request("c1", source: F.sourceB))
        #expect(env.coordinator.problem == .sourceUnavailable)
    }

    @Test func replaceWithDisabledSourceIsRefusedVisibly() async {
        let env = env()
        env.context(.multiview)
        await env.coordinator.addToMultiview(F.request("c1"))
        await settle()
        let tile = env.coordinator.multiview.tiles[0]
        let engines = env.hub.engines.count
        let ok = await env.coordinator.replace(tileID: tile.id, with: F.request("c2", source: F.sourceB))
        #expect(!ok)
        #expect(env.coordinator.problem == .sourceUnavailable)
        #expect(env.coordinator.sourceRefusalMessage != nil)
        #expect(env.coordinator.multiview.tiles[0].controller.currentCandidate.channel.id == F.id("c1"))
        #expect(env.hub.engines.count == engines)
    }

    @Test func addToMultiviewDisabledWhileAwaitingValidationIsRefusedVisibly() async {
        let env = env(validation: true, sources: [F.sourceA, F.sourceB])
        env.context(.multiview)
        let add = Task { await env.coordinator.addToMultiview(F.request("c2", source: F.sourceB)) }
        await settle()
        #expect(env.coordinator.problem == nil)
        env.coordinator.restrictSources(to: [F.sourceA])
        env.coordinator.reconcileChannels([:], completeSources: [])
        await add.value
        await settle()
        #expect(env.coordinator.problem == .sourceUnavailable)
        #expect(env.coordinator.sourceRefusalMessage != nil)
        #expect(env.coordinator.multiview.tiles.isEmpty)
        #expect(env.hub.engines.isEmpty)
    }

    @Test func replaceDisabledWhileAwaitingValidationIsRefusedVisibly() async {
        let env = env(validation: true, sources: [F.sourceA, F.sourceB])
        env.context(.multiview)
        env.coordinator.reconcileChannels(F.lookup(["c1"]), completeSources: [F.sourceA])
        await env.coordinator.addToMultiview(F.request("c1"))
        await settle()
        let tile = env.coordinator.multiview.tiles[0]
        #expect(env.coordinator.problem == nil)
        let replace = Task { await env.coordinator.replace(tileID: tile.id, with: F.request("c2", source: F.sourceB)) }
        await settle()
        env.coordinator.restrictSources(to: [F.sourceA])
        env.coordinator.reconcileChannels([:], completeSources: [])
        let ok = await replace.value
        await settle()
        #expect(!ok)
        #expect(env.coordinator.problem == .sourceUnavailable)
        #expect(env.coordinator.sourceRefusalMessage != nil)
        #expect(env.coordinator.multiview.tiles[0].controller.currentCandidate.channel.id == F.id("c1"))
    }

    @Test func refusalWhileSinglePlayerIsUpIsNotAlertedAndCloseClearsIt() async {
        let env = env()
        env.context(.search)
        await env.coordinator.play(F.request("c1"))
        await settle()
        let single = env.coordinator.singlePlayer!
        env.coordinator.restrictSources(to: [])
        await env.coordinator.addToMultiview(F.request("c1"), fromSingleID: single.id)
        #expect(env.coordinator.problem == .sourceUnavailable)
        #expect(env.coordinator.sourceRefusalMessage == nil)
        #expect(env.coordinator.multiview.tiles.isEmpty)
        env.coordinator.closeSingle(id: single.id)
        #expect(env.coordinator.problem == nil)
        #expect(env.coordinator.sourceRefusalMessage == nil)
    }
}
