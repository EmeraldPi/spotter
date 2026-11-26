import Foundation
import SpotterFeed
import SpotterModels
import Testing
@testable import SpotterTV

/// Characterization of the Games feed the row-end UI tests walk (`TVUI.featuredGameIDs`, `TVUI.firstLeagueRowGameIDs` mirror the
/// literals here; the UI target can't import app code). The demo feed is built by the same `HomeFeedBuilder` call `TVGamesView` makes.
@MainActor @Suite struct TVRowEndFixtureTests {
    private func feed() -> HomeFeed {
        HomeFeedBuilder.build(
            games: PreviewData.games, day: .today, filter: FeedFilter(), preferences: PreviewData.preferences, now: .now, calendar: .current)
    }

    @Test func featuredRowOrderIsStable() {
        #expect(feed().featured.map(\.id) == ["401910007", "401929763", "401910006"])
    }

    @Test func firstLeagueRowOrderIsStable() throws {
        let row = try #require(feed().rows.first)
        #expect(row.games.map(\.id) == ["401910006", "401910005", "401910002", "401910003", "401910004", "401910007"])
    }
}
