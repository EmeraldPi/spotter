import Foundation
import Playback
import SpotterModels
import Testing
@testable import Spotter

@MainActor
@Suite struct PlayerPresentationTests {
    typealias F = PlaybackAppFixtures

    private func started(_ env: PlaybackEnv, _ keys: String...) async -> PlaybackController {
        let candidates = keys.map { PlaybackCandidate(channel: F.channel($0), sourceName: "Source") }
        let queue = PlaybackQueue(candidates: candidates, selected: F.id(keys[0]))!
        await env.coordinator.play(PlaybackRequest(game: nil, kind: .name, queue: queue))
        await settle()
        return env.coordinator.singlePlayer!
    }

    @Test func closeStopsOnlyPresentedControllerAndIsIdempotent() async {
        let env = PlaybackEnv(); env.ready()
        let a = await started(env, "a")
        env.coordinator.closeSingle(id: a.id)
        env.coordinator.closeSingle(id: a.id)
        #expect(env.coordinator.singlePlayer == nil)
        #expect(env.hub.liveCount == 0)
        #expect(a.status == .idle)
    }

    @Test func staleCloseCannotStopNewerPlayerAfterSourceInvalidation() async {
        let env = PlaybackEnv(); env.ready()
        let a = await started(env, "a")
        env.coordinator.restrictSources(to: [])  // A is invalidated
        #expect(a.isTerminal)
        env.coordinator.restrictSources(to: [F.sourceA])
        let b = await started(env, "b")
        env.coordinator.closeSingle(id: a.id)
        #expect(env.coordinator.singlePlayer === b)
        #expect(env.hub.liveCount == 1)
    }

    @Test func aThenBReplacesPresentationIdentity() async {
        let env = PlaybackEnv(); env.ready()
        let a = await started(env, "a")
        await env.coordinator.play(F.request("b"))
        await settle()
        let b = env.coordinator.singlePlayer!
        #expect(b.id != a.id)
        #expect(b.currentCandidate.id == F.id("b"))
        #expect(env.coordinator.singlePlayer?.request.id == b.request.id)
        #expect(a.status == .idle && !a.isLoaded)
        #expect(env.hub.liveCount == 1)
    }

    @Test func addCancellationLeavesPlaybackActive() async {
        let env = PlaybackEnv(); env.ready()
        env.context(.multiview, limit: 4)
        for key in ["m1", "m2", "m3", "m4"] { await env.coordinator.addToMultiview(F.request(key)) }
        await settle()
        env.context(.games, limit: 4)
        let single = await started(env, "s")
        await env.coordinator.addToMultiview(single.request, fromSingleID: single.id)
        let addition = env.coordinator.pendingAddition
        #expect(addition != nil)
        env.coordinator.cancelAddition(id: addition!.id)
        #expect(env.coordinator.pendingAddition == nil)
        #expect(env.coordinator.singlePlayer === single)
        #expect(single.isLoaded)
    }

    @Test func pauseAndPlayRouteThroughOwnedController() async {
        let env = PlaybackEnv(); env.ready()
        let single = await started(env, "a")
        await env.coordinator.setPlaying(singleID: single.id, playing: false)
        #expect(!single.wantsToPlay)
        await env.coordinator.setPlaying(singleID: single.id, playing: true)
        await settle()
        #expect(single.wantsToPlay)
        await env.coordinator.setPlaying(singleID: UUID(), playing: false)  // stale ID ignored
        #expect(single.wantsToPlay)
    }

    @Test func tryNextAndRetryRequireOwnership() async {
        let env = PlaybackEnv(); env.ready()
        let single = await started(env, "a", "b")
        await env.coordinator.tryNext(singleID: UUID())
        #expect(single.currentCandidate.id == F.id("a"))
        await env.coordinator.tryNext(singleID: single.id)
        await settle()
        #expect(single.currentCandidate.id == F.id("b"))
        let loads = env.hub.engines.count
        await env.coordinator.retry(singleID: single.id)
        await settle()
        #expect(env.hub.engines.count == loads + 1)
        #expect(env.hub.liveCount == 1)
    }
}

@MainActor
@Suite struct PlayerPresentationBindingTests {
    typealias F = PlaybackAppFixtures

    @Test func inFlightDismissalOfAcannotCloseReplacementB() async {
        let env = PlaybackEnv(); env.ready()
        await env.coordinator.play(F.request("a"))
        await settle()
        let a = env.coordinator.singlePlayer!
        let bindingForA = PlayerPresentation.binding(coordinator: env.coordinator)
        #expect(bindingForA.wrappedValue === a)
        await env.coordinator.play(F.request("b"))
        await settle()
        let b = env.coordinator.singlePlayer!
        bindingForA.wrappedValue = nil  // A's dismissal arrives after B replaced it
        #expect(env.coordinator.singlePlayer === b)
        #expect(env.hub.liveCount == 1)
        PlayerPresentation.binding(coordinator: env.coordinator).wrappedValue = nil  // B's own dismissal closes B
        #expect(env.coordinator.singlePlayer == nil)
        #expect(env.hub.liveCount == 0)
    }
}
