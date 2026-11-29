import Foundation
import SpotterFeed
import Testing
@testable import Spotter

/// The demo feed is built at the demo's own clock, never the wall clock, so Featured cannot gain a "starting soon"
/// card with the time of day; production stores never pin a clock.
@MainActor @Suite struct DemoFeedClockTests {
    @Test func productionStoreUsesTheRealClock() {
        let real = Date(timeIntervalSince1970: 1_795_262_400)
        #expect(ScheduleStore(previewGames: []).feedNow(real) == real)
    }

    @Test func demoStoreIgnoresTheWallClock() {
        let captured = Date.now  // one instant: the store and the expectation must name the same day
        let store = PreviewData.scheduleStore(now: captured)
        let pinned = store.feedNow(captured)
        #expect(store.feedNow(.distantPast) == pinned)
        #expect(store.feedNow(.distantFuture) == pinned)
        #expect(pinned == PreviewData.demoNow(startOfToday: Calendar.current.startOfDay(for: captured), calendar: .current))
    }

    @Test func demoFeedAtItsClockHasNoStartingSoonCard() {
        let store = PreviewData.scheduleStore()
        let now = store.feedNow(.distantPast)
        let feed = HomeFeedBuilder.build(
            games: store.games, day: .today, filter: FeedFilter(), preferences: PreviewData.preferences, now: now,
            calendar: .current)
        // Live games and the favorite only; every other scheduled demo game starts at least an hour from the demo clock.
        let scheduledOthers = store.games.filter {
            $0.status.state == .scheduled && abs($0.startDate.timeIntervalSince(now)) <= HomeFeedBuilder.soonWindow
        }
        #expect(scheduledOthers.isEmpty)
        #expect(feed.featured.map(\.id) == ["401910007", "401929763", "401910006"])
    }
}
