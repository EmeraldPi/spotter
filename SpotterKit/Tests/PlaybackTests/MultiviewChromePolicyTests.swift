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

    @Test(arguments: [true, false])
    func backdropIsBlackOnlyWithTiles(hasTiles: Bool) {
        // The backdrop does not depend on the root appearance (light, dark or system): video is always on black.
        #expect(MultiviewChromePolicy.backdrop(hasTiles: hasTiles) == (hasTiles ? .black : .theme))
    }

    @Test func toolbarPillShrinksInCompactHeight() {
        #expect(MultiviewChromePolicy.toolbarPillMinHeight(compactHeight: false) == 44)
        #expect(MultiviewChromePolicy.toolbarPillMinHeight(compactHeight: true) == 32)
    }

    @Test func tileReadoutInsetIsPositiveAndSmallerForTinyTiles() {
        #expect(MultiviewChromePolicy.tileReadoutInset(tileHeight: 400) == 6)
        #expect(MultiviewChromePolicy.tileReadoutInset(tileHeight: 90) == 4)
    }
}
