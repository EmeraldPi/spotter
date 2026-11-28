import Playback
import Testing
@testable import Spotter

@Suite struct PlayerControlLabelsTests {
    @Test func fitOffersFill() {
        let label = PlayerControlLabels.gravity(.fit)
        #expect(label.title == "Fill screen")
        #expect(label.value == "Fit")
        #expect(label.systemImage == "arrow.up.left.and.arrow.down.right")
    }

    @Test func fillOffersFit() {
        let label = PlayerControlLabels.gravity(.fill)
        #expect(label.title == "Fit to screen")
        #expect(label.value == "Fill")
        #expect(label.systemImage == "arrow.down.right.and.arrow.up.left")
    }
}
