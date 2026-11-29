import Foundation
import SpotterFeed
import SpotterModels
import Testing
@testable import SpotterTV

/// Characterization of the Games feed the row-end UI tests walk (`TVUI.featuredGameIDs`, `TVUI.firstLeagueRowGameIDs` mirror the
/// literals here; the UI target can't import app code). The demo feed is built by the same `HomeFeedBuilder` call `TVGamesView` makes.
@MainActor @Suite struct TVRowEndFixtureTests {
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
    ]
    private static let times = [(1, 1), (12, 0), (18, 0), (23, 59)]  // 01:01 stands in for 00:01 (Santiago has no 00:xx)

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
        }
        // Featured = live + starting soon (30 min either side of kickoff) + today's favorites. The demo's scheduled games
        // run from 14:00 (offsets are absolute hours from the start of the day, so a DST day shifts them) in 40-minute
        // steps, so a clock inside one of those windows adds a "starting soon" card. Everywhere else the row is the
        // three-card base set that `TVUI.featuredGameIDs` walks.
        let base = ["401910007", "401929763", "401910006"]
        let withSoon: [String: [String]] = [
            "America/New_York 11/1 18:0": ["401910007", "401929763", "401929703", "401910006"],
            "America/Santiago 9/6 18:0": ["401910007", "401929763", "401910003", "401910004", "401910006"],
        ]
        for (label, feed) in feeds() {
            #expect(feed.featured.map(\.id) == withSoon[label, default: base], "\(label)")
        }
    }

    @Test func demoFeedClockAdmitsNoStartingSoonCard() {
        // `TVGamesView` builds the demo feed at `scheduleStore.feedNow`, which is the demo clock, whatever the wall clock is.
        let store = PreviewData.scheduleStore()
        let feed = HomeFeedBuilder.build(
            games: store.games, day: .today, filter: FeedFilter(), preferences: PreviewData.preferences,
            now: store.feedNow(.distantFuture), calendar: .current)
        #expect(feed.featured.map(\.id) == ["401910007", "401929763", "401910006"])
    }

    @Test func firstLeagueRowOrderIsStable() throws {
        for (label, feed) in feeds() {
            let row = try #require(feed.rows.first, "\(label)")
            #expect(row.games.map(\.id) == ["401910006", "401910005", "401910002", "401910003", "401910004", "401910007"], "\(label)")
        }
    }
}
