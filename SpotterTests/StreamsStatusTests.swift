import Testing
@testable import Spotter

struct StreamsStatusTests {
    @Test func noSourcesWinsOverEverything() {
        #expect(StreamsStatus.resolve(hasSources: false, hasEnabledSources: false, isPending: true, matches: nil) == .noSources)
    }

    @Test func allSourcesDisabledAsksToTurnOneOn() {
        #expect(StreamsStatus.resolve(hasSources: true, hasEnabledSources: false, isPending: false, matches: nil) == .noEnabledSources)
        #expect(StreamsStatus.resolve(hasSources: true, hasEnabledSources: false, isPending: true, matches: nil) == .noEnabledSources)
    }

    @Test func enabledSourcesPendingThenNoStreams() {
        #expect(StreamsStatus.resolve(hasSources: true, hasEnabledSources: true, isPending: true, matches: nil) == .pending)
        #expect(StreamsStatus.resolve(hasSources: true, hasEnabledSources: true, isPending: false, matches: nil) == .noStreams)
    }
}
