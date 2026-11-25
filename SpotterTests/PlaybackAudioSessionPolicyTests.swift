import AVFAudio
import Testing
@testable import Spotter

@Suite struct PlaybackAudioSessionPolicyTests {
    @Test func iOSKeepsTheDefaultPolicy() {
        #expect(PlaybackAudioSession.routeSharingPolicy == .default)
    }
}
