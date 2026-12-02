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

    @Test func airplayMovableDemoClearsOnTapUnderThePhonePolicyAndStaysInertOnTheDefault() async {
        // iOS demo entry: picture-in-picture policy, so Show on AirPlay really moves the picture.
        let phone = PlaybackCoordinator.preview(scenario: .airplayMovable, singlePolicy: .pictureInPicture)
        await phone.play(PlaybackPreviewData.request(.single))
        await settle()
        let single = phone.singlePlayer
        #expect(single?.airPlay.pictureCanMoveToReceiver == true)
        #expect(AirPlayNoticePresentation.make(single?.airPlay ?? .none)?.actionTitle == "Show on AirPlay")
        single?.showVideoOnReceiver()
        await settle()
        #expect(single?.airPlay == PlaybackAirPlayState.none)
        // The receiver shows the video: the centered overlay owns the on-receiver message, not the inline notice.
        #expect(single?.isExternalVideoActive == true)
        #expect(
            PlayerAirPlayPlacement.overlayNotice(isExternalVideoActive: single?.isExternalVideoActive ?? false)?.message
                == "This video is playing on AirPlay.")
        #expect(
            PlayerAirPlayPlacement.inlineNotice(
                airPlay: single?.airPlay ?? .none, movePending: single?.isReceiverMovePending ?? true,
                isExternalVideoActive: single?.isExternalVideoActive ?? true) == nil)
        // A replacement load (retry) must not stall on "Moving…": the staged consent applies to the new engine,
        // and the receiver still shows the video.
        single?.retry()
        await settle(200)
        #expect(single?.airPlay == PlaybackAirPlayState.none)
        #expect(single?.isExternalVideoActive == true)
        #expect(single?.isReceiverMovePending == false)
        // The shared default (TV) keeps `.standard`: the tap never reaches the engine, and nothing is external.
        let tv = PlaybackCoordinator.preview(scenario: .airplayMovable)
        await tv.play(PlaybackPreviewData.request(.single))
        await settle()
        tv.singlePlayer?.showVideoOnReceiver()
        #expect(tv.singlePlayer?.airPlay.pictureCanMoveToReceiver == true)
        #expect(tv.singlePlayer?.isExternalVideoActive == false)
    }
}
