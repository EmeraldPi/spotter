import Testing
import Playback
@testable import Spotter

@MainActor @Suite struct InitialPlaybackArgumentTests {
    private let demo = "-SpotterDemoContent"

    @Test func parsesEveryPlaybackScenario() {
        let expected: [(String, PlaybackDemoScenario)] = [
            ("single", .single), ("reconnecting", .reconnecting), ("error", .error),
            ("connection-limit", .connectionLimit), ("replacement", .replacement),
        ]
        for (value, scenario) in expected {
            #expect(InitialPlaybackArgument.parse([demo, "-SpotterPlaybackDemo", value]) == scenario)
        }
    }

    @Test func parsesNewDemoScenarios() {
        #expect(InitialPlaybackArgument.parse([demo, "-SpotterPlaybackDemo", "tracks"]) == .tracks)
        #expect(InitialPlaybackArgument.parse([demo, "-SpotterPlaybackDemo", "airplay-local"]) == .airplayLocal)
        #expect(InitialPlaybackArgument.parse([demo, "-SpotterPlaybackDemo", "airplay-movable"]) == .airplayMovable)
        #expect(PlaybackDemoScenario.allCases.count == 8)
    }

    @Test func requiresDemoContent() {
        #expect(InitialPlaybackArgument.parse(["-SpotterPlaybackDemo", "single"]) == nil)
    }

    @Test func rejectsMissingOrUnknownValues() {
        #expect(InitialPlaybackArgument.parse([demo, "-SpotterPlaybackDemo"]) == nil)
        #expect(InitialPlaybackArgument.parse([demo, "-SpotterPlaybackDemo", "https://x.invalid/a.ts"]) == nil)
        #expect(InitialPlaybackArgument.parse([demo, "-SpotterPlaybackDemo", "bogus"]) == nil)
        #expect(InitialPlaybackArgument.parse([demo]) == nil)
    }

    @Test func demoCoordinatorConstructionIsFake() async {
        let coordinator = PlaybackCoordinator.preview(scenario: .single)
        await coordinator.play(PlaybackPreviewData.request(.single))
        await settle()
        // Only the scripted fake driver can reach .playing for a `.invalid` URL without a network or audio session.
        #expect(coordinator.singlePlayer?.status == .playing)
        if let single = coordinator.singlePlayer { coordinator.closeSingle(id: single.id) }
        #expect(coordinator.singlePlayer == nil)
    }
}
