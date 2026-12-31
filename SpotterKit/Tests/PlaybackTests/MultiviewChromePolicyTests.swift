import Testing
@testable import Playback

struct MultiviewChromePolicyTests {
    @Test func darkChromeOnlyWithTiles() {
        #expect(MultiviewChromePolicy.forcesDarkChrome(hasTiles: true))
        #expect(!MultiviewChromePolicy.forcesDarkChrome(hasTiles: false))
    }

    @Test func voiceOverKeepsChromeShown() {
        #expect(MultiviewChromePolicy.showsChrome(chromeVisible: false, voiceOverEnabled: true))
        #expect(MultiviewChromePolicy.showsChrome(chromeVisible: true, voiceOverEnabled: false))
        #expect(!MultiviewChromePolicy.showsChrome(chromeVisible: false, voiceOverEnabled: false))
    }

    @Test func tappingATileShowsItsControlsAndTappingAgainHidesThem() {
        #expect(MultiviewChromePolicy.controlledTile(tapped: 1, current: nil, chromeVisible: true) == 1)
        #expect(MultiviewChromePolicy.controlledTile(tapped: 2, current: 1, chromeVisible: true) == 2)
        #expect(MultiviewChromePolicy.controlledTile(tapped: 1, current: 1, chromeVisible: true) == nil)
        // Controls that faded with the chrome come back on the first tap.
        #expect(MultiviewChromePolicy.controlledTile(tapped: 1, current: 1, chromeVisible: false) == 1)
    }
}
