import AetherEngine
import Testing
@testable import Playback

struct PlaybackPhaseMappingTests {
    @Test func phasesMapToStatuses() {
        #expect(PlaybackPhaseMapping.status(.idle) == .idle)
        #expect(PlaybackPhaseMapping.status(.loading) == .loading)
        #expect(PlaybackPhaseMapping.status(.playing) == .playing)
        #expect(PlaybackPhaseMapping.status(.paused) == .paused)
        #expect(PlaybackPhaseMapping.status(.ended) == .ended)
        #expect(PlaybackPhaseMapping.status(.rebuffering) == .rebuffering)
        #expect(PlaybackPhaseMapping.status(.seeking) == .rebuffering)
        #expect(PlaybackPhaseMapping.status(.stalled(reconnecting: true)) == .reconnecting)
        #expect(PlaybackPhaseMapping.status(.stalled(reconnecting: false)) == .rebuffering)
        #expect(PlaybackPhaseMapping.status(.error("a secret https://u:p@h.invalid/x")) == .failed)
    }
}
