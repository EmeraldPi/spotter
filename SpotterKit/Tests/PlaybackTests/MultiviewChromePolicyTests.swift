import Testing
@testable import Playback

struct MultiviewChromePolicyTests {
    @Test func darkChromeOnlyWithTiles() {
        #expect(MultiviewChromePolicy.forcesDarkChrome(hasTiles: true))
        #expect(!MultiviewChromePolicy.forcesDarkChrome(hasTiles: false))
    }

    @Test func controlBarReplacesTheTabBarOnlyWithTiles() {
        func shows(tiles: Bool, chrome: Bool, voiceOver: Bool, replaced: Bool) -> Bool {
            MultiviewChromePolicy.showsTabBar(
                hasTiles: tiles, chromeVisible: chrome, voiceOverEnabled: voiceOver, controlBarReplacesTabBar: replaced)
        }
        // iPhone: the control bar has its own way out, so the tab bar stays away even with the chrome or VoiceOver on.
        #expect(!shows(tiles: true, chrome: true, voiceOver: false, replaced: true))
        #expect(!shows(tiles: true, chrome: false, voiceOver: true, replaced: true))
        #expect(shows(tiles: false, chrome: false, voiceOver: false, replaced: true))
        // iPad and Apple TV: unchanged.
        #expect(shows(tiles: true, chrome: true, voiceOver: false, replaced: false))
        #expect(shows(tiles: true, chrome: false, voiceOver: true, replaced: false))
        #expect(!shows(tiles: true, chrome: false, voiceOver: false, replaced: false))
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
