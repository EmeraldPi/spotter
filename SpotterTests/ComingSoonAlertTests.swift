import Testing
@testable import Spotter

struct ComingSoonAlertTests {
    @Test func playbackCopy() {
        let alert = ComingSoonAlert.playback("ESPN HD")
        #expect(alert.title == "Playback is coming soon")
        #expect(alert.message == "Playing ESPN HD arrives in the next update.")
    }

    @Test func multiviewCopy() {
        let alert = ComingSoonAlert.multiview
        #expect(alert.title == "Multiview is coming soon")
        #expect(alert.message == "Watching several games at once arrives in the next update.")
    }
}
