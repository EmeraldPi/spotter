import Foundation
import Playback
import SpotterModels
import Testing
@testable import SpotterTV

/// The TV single player gets tracks and media facts, and none of the iOS-only player features.
@MainActor
@Suite struct TVPlaybackPolicyTests {
    @Test func tvSingleOnlyAddsMediaReporting() async {
        let env = PlaybackEnv(singlePolicy: TVPlayerPolicy.single)  // what `SpotterTVApp` passes
        env.ready()
        await env.coordinator.play(PlaybackAppFixtures.request("s1"))
        await settle()
        let engine = env.hub.engines[0]
        #expect(engine.seamCalls == ["policy=mediaReporting"])  // no "claim", "pip=" or "nativeRendering="
        #expect(engine.claimCount == 0)
    }

    @Test func trackPicksRoundTripInTheTracksDemo() async throws {
        let coordinator = PlaybackCoordinator.preview(scenario: .tracks, singlePolicy: TVPlayerPolicy.single)
        coordinator.restrictSources(to: [PlaybackAppFixtures.sourceA])
        coordinator.applyContext(selectedTab: .games, scenePhase: .active, visibleLimit: 4)
        await coordinator.play(PlaybackAppFixtures.request("s1"))
        await settle()
        let controller = try #require(coordinator.singlePlayer)
        controller.selectSubtitle(id: 4)
        controller.selectAudio(id: 2)
        await settle()
        #expect(controller.selectedSubtitleID == 4)
        #expect(controller.subtitleOwnership == .overlay)
        #expect(controller.selectedAudioID == 2)
        #expect(controller.mediaFacts.videoCodec == "h264")
    }

    @Test func movingBetweenControlsUsesTheNormalWindow() {
        #expect(TVPlayerPolicy.window(from: .playPause, to: .mute, isShown: true) == .normal)
        #expect(TVPlayerPolicy.window(from: .audio, to: .mute, isShown: true) == .normal)
    }

    @Test func aTrackMenuKeepsTheControlsUpWhileItIsOpen() {
        #expect(TVPlayerPolicy.window(from: .mute, to: .subtitles, isShown: true) == .menu)
        #expect(TVPlayerPolicy.window(from: .subtitles, to: nil, isShown: true) == .menu)
        // The menu closed: back to the normal window.
        #expect(TVPlayerPolicy.window(from: nil, to: .subtitles, isShown: true) == .normal)
    }

    @Test func theStreamInformationMenuKeepsTheControlsUpWhileItIsOpen() {
        #expect(TVPlayerPolicy.window(from: .add, to: .info, isShown: true) == .menu)
        #expect(TVPlayerPolicy.window(from: .info, to: nil, isShown: true) == .menu)
        #expect(TVPlayerPolicy.window(from: nil, to: .info, isShown: true) == .normal)
    }

    @Test func removedControlsAreNeverRevealedByLosingFocus() {
        #expect(TVPlayerPolicy.window(from: .audio, to: nil, isShown: false) == nil)
        #expect(TVPlayerPolicy.window(from: .playPause, to: nil, isShown: true) == nil)
    }

    @Test func pictureSubtitlesClearTheControlsOnlyWhenTheyWouldBeCovered() {
        let low = CGRect(x: 0.25, y: 0.75, width: 0.5, height: 0.125)
        let high = CGRect(x: 0.25, y: 0.125, width: 0.5, height: 0.125)
        let tall = CGRect(x: 0, y: 0.125, width: 1, height: 0.875)
        // Controls hidden (and always on iPhone): exactly where the stream put it.
        #expect(PlayerSubtitlePlacement.top(of: low, in: 1000, clearance: 0) == 750)
        // Controls showing: a covered picture ends 190 points above the bottom; one already clear stays put.
        #expect(PlayerSubtitlePlacement.top(of: low, in: 1000, clearance: 190) == 685)
        #expect(PlayerSubtitlePlacement.top(of: high, in: 1000, clearance: 190) == 125)
        // A picture too tall to clear the controls stops at the top edge.
        #expect(PlayerSubtitlePlacement.top(of: tall, in: 1000, clearance: 190) == 0)
    }
}
