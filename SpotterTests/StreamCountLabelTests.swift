import SpotterModels
import Testing
@testable import Spotter

@MainActor
struct StreamCountLabelTests {
    @Test func singularForOne() { #expect(StreamCountLabel.text(count: 1) == "1 stream") }
    @Test func pluralForMany() { #expect(StreamCountLabel.text(count: 3) == "3 streams") }
    @Test func nilForZero() { #expect(StreamCountLabel.text(count: 0) == nil) }

    @Test func hiddenWithoutEnabledSources() {
        #expect(StreamCountLabel.visibleCount(hasEnabledSources: false, isPending: false, state: .scheduled, count: 3) == nil)
    }
    @Test func hiddenWhilePending() {
        #expect(StreamCountLabel.visibleCount(hasEnabledSources: true, isPending: true, state: .live, count: 3) == nil)
    }
    @Test func hiddenForFinal() {
        #expect(StreamCountLabel.visibleCount(hasEnabledSources: true, isPending: false, state: .final, count: 3) == nil)
    }
    @Test func hiddenForZero() {
        #expect(StreamCountLabel.visibleCount(hasEnabledSources: true, isPending: false, state: .live, count: 0) == nil)
    }
    @Test func shownForScheduledAndLive() {
        #expect(StreamCountLabel.visibleCount(hasEnabledSources: true, isPending: false, state: .scheduled, count: 3) == 3)
        #expect(StreamCountLabel.visibleCount(hasEnabledSources: true, isPending: false, state: .live, count: 3) == 3)
    }
}
