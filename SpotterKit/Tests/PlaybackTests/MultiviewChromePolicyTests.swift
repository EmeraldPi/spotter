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
}
