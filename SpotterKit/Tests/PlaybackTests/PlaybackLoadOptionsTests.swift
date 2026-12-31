import AetherEngine
import Testing
@testable import Playback

struct PlaybackLoadOptionsTests {
    @Test(arguments: [PlaybackOutputRole.primary, .secondary], [true, false])
    func liveOptionsPolicy(role: PlaybackOutputRole, autoplay: Bool) {
        let options = PlaybackLoadOptions.live(role: role, autoplay: autoplay)
        #expect(options.isLive)
        #expect(options.dvrWindowSeconds == nil)
        #expect(!options.nativeRemoteHLS)
        #expect(options.liveJoinProfile == .fastZap)
        #expect(options.liveJoinStartsImmediately)
        #expect(!options.hostRetriesExhaustedLiveReplay)
        #expect(options.httpHeaders.isEmpty)
        #expect(options.maxConcurrentSourceRequests == nil)
        #expect(options.externalSubtitles.isEmpty)
        #expect(options.preferredSubtitleLanguages.isEmpty)
        #expect(options.nativeSubtitlePreferredLanguages.isEmpty)
        #expect(options.initialSubtitleTrackID == nil)
        #expect(!options.prepareNativeSubtitles)
        #expect(!options.eagerNativeSubtitleReaders)
        #expect(!options.serveIFramePlaylist)
        #expect(!options.generatesBackgroundScrubPreviews)
        #expect(options.autoplay == autoplay)
        #expect(options.sharedOutputRole == (role == .primary ? .primary : .secondary))
    }

    @Test(arguments: [PlaybackOutputRole.primary, .secondary], [true, false])
    func standardLoadOptionsMatchToday(role: PlaybackOutputRole, autoplay: Bool) {
        #expect(
            PlaybackLoadOptions.live(role: role, autoplay: autoplay, policy: .standard)
                == PlaybackLoadOptions.live(role: role, autoplay: autoplay))
        #expect(!PlaybackLoadOptions.live(role: role, autoplay: autoplay, policy: .standard).prepareNativeSubtitles)
    }

    @Test func mediaReportingLoadsLikeStandard() {
        #expect(
            PlaybackLoadOptions.live(role: .primary, autoplay: true, policy: .mediaReporting)
                == PlaybackLoadOptions.live(role: .primary, autoplay: true, policy: .standard))
    }

    @Test func pictureInPictureLoadOptionsPrepareNativeSubtitlesLazily() {
        let options = PlaybackLoadOptions.live(role: .primary, autoplay: true, policy: .pictureInPicture)
        #expect(options.prepareNativeSubtitles)
        #expect(!options.eagerNativeSubtitleReaders)
        #expect(options.preferredSubtitleLanguages.isEmpty)
        #expect(options.nativeSubtitlePreferredLanguages.isEmpty)
        #expect(options.isLive)
        #expect(options.dvrWindowSeconds == nil)
        #expect(options.liveJoinProfile == .fastZap)
        // Only the native-subtitle declaration differs from the standard policy.
        var expected = PlaybackLoadOptions.live(role: .primary, autoplay: true, policy: .standard)
        expected.prepareNativeSubtitles = true
        #expect(options == expected)
    }
}
