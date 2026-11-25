import AVFAudio
import Testing
@testable import SpotterTV

@Suite struct TVAudioSessionPolicyTests {
    @Test func tvDeclaresLongFormAudioLikeTheEngine() {
        #expect(PlaybackAudioSession.routeSharingPolicy == .longFormAudio)
    }
}
