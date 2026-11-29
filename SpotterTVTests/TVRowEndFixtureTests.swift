import Foundation
import SpotterFeed
import SpotterModels
import Testing
@testable import SpotterTV

/// Characterization of the Games feed the row-end UI tests walk (`TVUI.featuredGameIDs`, `TVUI.firstLeagueRowGameIDs` mirror the
/// literals here; the UI target can't import app code). The demo feed is built by the same `HomeFeedBuilder` call `TVGamesView` makes.
@MainActor @Suite struct TVRowEndFixtureTests {
    /// A fixed calendar and two days (an ordinary one and a DST change) at four times of day: the feed must not
    /// depend on the wall clock.
    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        return calendar
    }()
    private static let days = [DateComponents(year: 2026, month: 11, day: 25), DateComponents(year: 2026, month: 11, day: 1)]
    private static let times = [(0, 1), (12, 0), (18, 0), (23, 59)]

    private func feed(startOfToday: Date, now: Date, calendar: Calendar) -> HomeFeed {
        HomeFeedBuilder.build(
            games: PreviewData.makeGames(startOfToday: startOfToday, calendar: calendar), day: .today, filter: FeedFilter(),
            preferences: PreviewData.preferences, now: now, calendar: calendar)
    }

    /// Every (day, time of day) pair, as `(label, feed)`.
    private func feeds() -> [(String, HomeFeed)] {
        let calendar = Self.calendar
        return Self.days.flatMap { components -> [(String, HomeFeed)] in
            let start = calendar.startOfDay(for: calendar.date(from: components)!)
            return Self.times.map { hour, minute in
                let now = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: start)!
                return ("\(components.month!)/\(components.day!) \(hour):\(minute)", feed(startOfToday: start, now: now, calendar: calendar))
            }
        }
    }

    @Test func featuredRowOrderIsStable() {
        for (label, feed) in feeds() {
            #expect(feed.featured.map(\.id) == ["401910007", "401929763", "401910006"], "\(label)")
        }
    }

    @Test func firstLeagueRowOrderIsStable() throws {
        for (label, feed) in feeds() {
            let row = try #require(feed.rows.first, "\(label)")
            #expect(row.games.map(\.id) == ["401910006", "401910005", "401910002", "401910003", "401910004", "401910007"], "\(label)")
        }
    }
}
