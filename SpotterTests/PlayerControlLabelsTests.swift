import Testing
@testable import Spotter

@Suite struct PlayerControlLabelsTests {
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
