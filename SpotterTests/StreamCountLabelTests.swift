import SpotterModels
import Testing
@testable import Spotter

struct StreamCountLabelTests {
    @Test func singularForOne() { #expect(StreamCountLabel.text(count: 1) == "1 stream") }
    @Test func pluralForMany() { #expect(StreamCountLabel.text(count: 3) == "3 streams") }
    @Test func nilForZero() { #expect(StreamCountLabel.text(count: 0) == nil) }

    @Test func hiddenWithoutSources() {
        #expect(StreamCountLabel.visibleCount(hasSources: false, isPending: false, state: .scheduled, count: 3) == nil)
    }
    @Test func hiddenWhilePending() {
        #expect(StreamCountLabel.visibleCount(hasSources: true, isPending: true, state: .live, count: 3) == nil)
    }
    @Test func hiddenForFinal() {
        #expect(StreamCountLabel.visibleCount(hasSources: true, isPending: false, state: .final, count: 3) == nil)
    }
    @Test func hiddenForZero() {
        #expect(StreamCountLabel.visibleCount(hasSources: true, isPending: false, state: .live, count: 0) == nil)
    }
    @Test func shownForScheduledAndLive() {
        #expect(StreamCountLabel.visibleCount(hasSources: true, isPending: false, state: .scheduled, count: 3) == 3)
        #expect(StreamCountLabel.visibleCount(hasSources: true, isPending: false, state: .live, count: 3) == 3)
    }
}
