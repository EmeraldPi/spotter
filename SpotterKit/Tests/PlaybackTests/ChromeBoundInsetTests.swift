import Testing
@testable import Playback

struct ChromeBoundInsetTests {
    @Test func visibleSamplesUpdateTheInset() {
        var inset = ChromeBoundInset()
        inset.sample(live: 83, chromeVisible: true)
        #expect(inset.value == 83)
        inset.sample(live: 90, chromeVisible: true)
        #expect(inset.value == 90)
    }

    @Test func hiddenSamplesNeverChangeTheInset() {
        var inset = ChromeBoundInset()
        inset.sample(live: 83, chromeVisible: true)
        inset.sample(live: 34, chromeVisible: false)
        inset.sample(live: 0, chromeVisible: false)
        #expect(inset.value == 83)
    }

    @Test func resumesFollowingWhenVisibleAgain() {
        var inset = ChromeBoundInset(value: 83)
        inset.sample(live: 0, chromeVisible: false)
        inset.sample(live: 83, chromeVisible: true)
        #expect(inset.value == 83)
    }
}
