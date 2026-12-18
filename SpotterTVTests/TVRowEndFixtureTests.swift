import Foundation
import SpotterFeed
import SpotterModels
import Testing
@testable import SpotterTV

/// Characterization of the Games feed the row-end UI tests walk (`TVUI.featuredGameIDs`, `TVUI.firstLeagueRowGameIDs` mirror the
/// literals here; the UI target can't import app code). The demo feed is built by the same `HomeFeedBuilder` call `TVGamesView` makes.
@MainActor @Suite struct TVRowEndFixtureTests {
    // Scheduled Clippers favorite, then live NBA and soccer. Mirrored in TVUI.
    private let featuredIDs = ["401910006", "401910007", "401929763"]
    /// Fixed calendars and days (an ordinary day, a DST change, and a DST change that SKIPS midnight: Santiago on
    /// 2026-09-06 starts at 01:00) at four times of day: the feed must not depend on the wall clock.
    private static func calendar(_ zone: String) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: zone)!
        return calendar
    }
    private static let cases: [(calendar: Calendar, day: DateComponents)] = [
        (calendar("America/New_York"), DateComponents(year: 2026, month: 11, day: 25)),
        (calendar("America/New_York"), DateComponents(year: 2026, month: 11, day: 1)),
        (calendar("America/Santiago"), DateComponents(year: 2026, month: 9, day: 6)),
        // A 22-hour day (spring forward at 01:00): elapsed-hour fixture offsets once put the last game 20 minutes before 21:00.
        (calendar("Antarctica/Troll"), DateComponents(year: 2026, month: 3, day: 29)),
    ]
    private static let times = [(3, 1), (12, 0), (18, 0), (23, 59)]  // 03:01 is early morning that exists everywhere (Santiago has no 00:xx, Troll no 01:xx-02:xx on 3/29)

    private func feed(startOfToday: Date, now: Date, calendar: Calendar) -> HomeFeed {
        HomeFeedBuilder.build(
            games: PreviewData.makeGames(startOfToday: startOfToday, calendar: calendar), day: .today, filter: FeedFilter(),
            preferences: PreviewData.preferences, now: now, calendar: calendar)
    }

    /// Every (calendar day, time of day) pair, as `(label, feed)`.
    private func feeds() -> [(String, HomeFeed)] {
        Self.cases.flatMap { calendar, components -> [(String, HomeFeed)] in
            let start = calendar.startOfDay(for: calendar.date(from: components)!)
            return Self.times.map { hour, minute in
                let now = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: start)!
                return (
                    "\(calendar.timeZone.identifier) \(components.month!)/\(components.day!) \(hour):\(minute)",
                    feed(startOfToday: start, now: now, calendar: calendar))
            }
        }
    }

    @Test func featuredRowOrderIsStable() {
        // The demo clock is 21:00 local on every case day, also when midnight is skipped (Santiago 2026-09-06).
        for (calendar, components) in Self.cases {
            let start = calendar.startOfDay(for: calendar.date(from: components)!)
            let demoNow = PreviewData.demoNow(startOfToday: start, calendar: calendar)
            #expect(
                calendar.dateComponents([.day, .hour, .minute], from: demoNow)
                    == DateComponents(day: components.day, hour: 21, minute: 0),
                "\(calendar.timeZone.identifier)")
            // At the demo clock itself (what the pinned feed uses) the row is the base set, on every case day.
            let atDemo = feed(startOfToday: start, now: demoNow, calendar: calendar)
            #expect(atDemo.featured.map(\.id) == featuredIDs, "\(calendar.timeZone.identifier) demo clock")
        }
        // Featured = live + starting soon (30 min either side of kickoff) + today's favorites. The demo's scheduled games
        // sit at fixed LOCAL times (14:00 … 18:40, 40-minute steps, also on 22- and 25-hour days), so none of the four
        // clocks below (03:01, 12:00, 18:00, 23:59) is within 30 minutes of a kickoff and the row is the base set.
        for (label, feed) in feeds() {
            #expect(feed.featured.map(\.id) == featuredIDs, "\(label)")
        }
    }

    @Test func demoFeedClockAdmitsNoStartingSoonCard() {
        // `TVGamesView` builds the demo feed at `scheduleStore.feedNow`, which is the demo clock, whatever the wall clock is.
        let store = PreviewData.scheduleStore()
        let feed = HomeFeedBuilder.build(
            games: store.games, day: .today, filter: FeedFilter(), preferences: PreviewData.preferences,
            now: store.feedNow(.distantFuture), calendar: .current)
        #expect(feed.featured.map(\.id) == featuredIDs)
    }

    @Test func noLogosLaunchKeepsThePinnedClockAndGames() {
        // `-SpotterNoLogos` builds the store through the same factory: logos go, the clock and the slate stay.
        // One captured instant for both stores, so a run across midnight cannot compare two different days.
        let captured = Date.now
        let plain = PreviewData.scheduleStore(now: captured)
        let bare = PreviewData.scheduleStore(now: captured, transform: TVNoLogosArgument.withoutLogos)
        #expect(bare.feedNow(.distantFuture) == plain.feedNow(.distantPast))
        #expect(bare.games.map(\.id) == plain.games.map(\.id))
        #expect(bare.games.map(\.startDate) == plain.games.map(\.startDate))
        #expect(bare.games.allSatisfy { $0.home.logoURL == nil && $0.away.logoURL == nil })
        let feed = HomeFeedBuilder.build(
            games: bare.games, day: .today, filter: FeedFilter(), preferences: PreviewData.preferences,
            now: bare.feedNow(captured), calendar: .current)
        #expect(feed.featured.map(\.id) == featuredIDs)
    }

    @Test func firstLeagueRowOrderIsStable() throws {
        for (label, feed) in feeds() {
            let row = try #require(feed.rows.first, "\(label)")
            #expect(row.games.map(\.id) == ["401910006", "401910007", "401910005", "401910002", "401910003", "401910004"], "\(label)")
        }
    }
}
