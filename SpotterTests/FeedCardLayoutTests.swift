import SwiftUI
import Testing
@testable import Spotter

@Suite struct FeedCardLayoutTests {
    @Test func defaultSizeKeepsBaseWidths() {
        #expect(FeedCardLayout.width(scaled: 320, available: 402) == 320)
        #expect(FeedCardLayout.width(scaled: 220, available: 402) == 220)
    }

    @Test func largeTextIsCappedToTheContainer() {
        #expect(FeedCardLayout.width(scaled: 960, available: 370) == 370)
        #expect(FeedCardLayout.width(scaled: 960, available: 842) == 842)
        #expect(FeedCardLayout.width(scaled: 320, available: 370) == 320)
        #expect(FeedCardLayout.width(scaled: 100, available: -4) == 0)
    }

    @Test func footerWrapsOnlyAtAccessibilitySizes() {
        #expect(FeedCardLayout.footerLineLimit(for: .large) == 1)
        #expect(FeedCardLayout.footerLineLimit(for: .xxxLarge) == 1)
        #expect(FeedCardLayout.footerLineLimit(for: .accessibility1) == 3)
        #expect(FeedCardLayout.footerLineLimit(for: .accessibility5) == 3)
    }
}
