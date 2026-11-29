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

    @Test func portraitOffersLandscape() {
        let label = PlayerControlLabels.rotation(isLandscape: false)
        #expect(label.title == "Rotate to landscape")
        #expect(label.value == "Portrait")
    }

    @Test func landscapeOffersPortrait() {
        let label = PlayerControlLabels.rotation(isLandscape: true)
        #expect(label.title == "Rotate to portrait")
        #expect(label.value == "Landscape")
    }
}
