import Foundation
import Playback
import Testing

@testable import Spotter

/// The DEBUG tracks demo must behave like the production adapter: media facts before the lists, lists after `.playing`.
@MainActor
struct PreviewTracksDemoTests {
    @Test func rememberedAudioPickSurvivesARetryInTheTracksDemo() async {
        let controller = PlaybackController(
            request: PlaybackAppFixtures.request("a"),
            engineFactory: { _ in PreviewPlaybackEngine(behavior: .withTracks) })
        controller.sessionPolicy = .pictureInPicture
        controller.start(role: .primary)
        await settle()
        #expect(controller.audioTracks.count == 2)
        controller.selectAudio(id: 2)
        await settle()
        #expect(controller.selectedAudioID == 2)
        controller.retry()
        await settle(200)
        #expect(controller.selectedAudioID == 2)
    }
}
