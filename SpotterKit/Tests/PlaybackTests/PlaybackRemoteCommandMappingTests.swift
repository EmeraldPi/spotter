import AetherEngine
import Testing
@testable import Playback

struct PlaybackRemoteCommandMappingTests {
    @Test func playPauseToggleMap() {
        #expect(PlaybackRemoteCommandMapping.map(.play) == .play)
        #expect(PlaybackRemoteCommandMapping.map(.pause) == .pause)
        #expect(PlaybackRemoteCommandMapping.map(.togglePlayPause) == .togglePlayPause)
    }

    @Test func everythingElseIsUnsupported() {
        #expect(PlaybackRemoteCommandMapping.map(.skip(seconds: 10)) == .unsupported)
        #expect(PlaybackRemoteCommandMapping.map(.skip(seconds: -10)) == .unsupported)
        #expect(PlaybackRemoteCommandMapping.map(.changePosition(to: 4)) == .unsupported)
        #expect(PlaybackRemoteCommandMapping.map(.nextTrack) == .unsupported)
        #expect(PlaybackRemoteCommandMapping.map(.previousTrack) == .unsupported)
    }
}
