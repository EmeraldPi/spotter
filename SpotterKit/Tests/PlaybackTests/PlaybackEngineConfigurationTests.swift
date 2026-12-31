import Testing
@testable import Playback

struct PlaybackEngineConfigurationTests {
    @Test func standardPolicyKeepsTodaysForegroundOnlySettings() {
        let configuration = PlaybackEngineConfiguration.make(for: .standard)
        #expect(!configuration.backgroundPlaybackEnabled)
        #expect(configuration.backgroundTeardownGraceSeconds == 0)
        #expect(!configuration.ownsNowPlaying)
        #expect(!configuration.rendererAudioSessionActivationEnabled)
        #expect(!configuration.deactivatesAudioSessionOnStop)
        #expect(configuration.maximumSubtitleOffsetSeconds == 0)
    }

    @Test func mediaReportingPolicyConfiguresTheEngineLikeStandard() {
        #expect(PlaybackEngineConfiguration.make(for: .mediaReporting) == PlaybackEngineConfiguration.make(for: .standard))
    }

    @Test func pictureInPicturePolicyEnablesBackgroundAndNowPlaying() {
        let configuration = PlaybackEngineConfiguration.make(for: .pictureInPicture)
        #expect(configuration.backgroundPlaybackEnabled)
        #expect(configuration.backgroundTeardownGraceSeconds == 15)
        #expect(configuration.ownsNowPlaying)
        #expect(!configuration.rendererAudioSessionActivationEnabled)
        #expect(!configuration.deactivatesAudioSessionOnStop)
        #expect(configuration.maximumSubtitleOffsetSeconds == 0)
    }
}
