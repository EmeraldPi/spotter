import Testing

@testable import Playback

@Suite struct PlaybackTransportReconcilerTests {
    @Test func expectedTransitionsAreNotCommands() {
        var reconciler = PlaybackTransportReconciler()
        reconciler.expect(false)
        #expect(reconciler.observe(.paused, wantsToPlay: false, pipActive: true) == nil)
        reconciler.expect(true)
        #expect(reconciler.observe(.playing, wantsToPlay: true, pipActive: true) == nil)
    }

    @Test func expectationIsConsumedByTheFirstMatchingStatus() {
        var reconciler = PlaybackTransportReconciler()
        reconciler.expect(false)
        #expect(reconciler.observe(.paused, wantsToPlay: true, pipActive: true) == nil)
        // A second pause nobody asked for is now a command.
        #expect(reconciler.observe(.paused, wantsToPlay: true, pipActive: true) == .pause)
    }

    @Test func unexpectedPauseInPiPIsPause() {
        var reconciler = PlaybackTransportReconciler()
        #expect(reconciler.observe(.paused, wantsToPlay: true, pipActive: true) == .pause)
    }

    @Test func unexpectedPlayInPiPIsPlay() {
        var reconciler = PlaybackTransportReconciler()
        #expect(reconciler.observe(.playing, wantsToPlay: false, pipActive: true) == .play)
    }

    @Test func bufferingIsNeverTransport() {
        var reconciler = PlaybackTransportReconciler()
        for status in [PlaybackStatus.loading, .rebuffering, .reconnecting] {
            #expect(reconciler.observe(status, wantsToPlay: true, pipActive: true) == nil)
            #expect(reconciler.observe(status, wantsToPlay: false, pipActive: true) == nil)
        }
    }

    @Test func outsidePiPNothingIsReconciled() {
        var reconciler = PlaybackTransportReconciler()
        #expect(reconciler.observe(.paused, wantsToPlay: true, pipActive: false) == nil)
        #expect(reconciler.observe(.playing, wantsToPlay: false, pipActive: false) == nil)
    }

    @Test func agreeingStatusIsNotACommand() {
        var reconciler = PlaybackTransportReconciler()
        #expect(reconciler.observe(.playing, wantsToPlay: true, pipActive: true) == nil)
        #expect(reconciler.observe(.paused, wantsToPlay: false, pipActive: true) == nil)
    }
}
