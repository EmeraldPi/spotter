import Foundation
import Testing
@testable import SpotterTV

/// Characterization of the shared demo fixtures the TV UI tests lean on (`TVUI.liveGameID`, `TVUI.tomorrowGameID`,
/// `TVUI.tomorrowGameFragment` mirror the literals here; the UI target can't import app code).
@MainActor @Suite struct TVDemoFixtureTests {
    @Test func liveDemoGameIDIsStable() {
        #expect(PreviewData.liveGame.id == "401910007")
    }

    @Test func tomorrowDemoGameIsStable() {
        let games = PreviewData.games
        let calendar = Calendar.current
        let game = games[8]
        #expect(game.id == "401861196")
        #expect(calendar.isDateInTomorrow(game.startDate))
        #expect(games.prefix(8).allSatisfy { !calendar.isDateInTomorrow($0.startDate) })
        // A scheduled card speaks the competitors' short names; "Romania" appears on this game's card only.
        #expect(game.accessibilitySummary.contains("Romania"))
        #expect(games.prefix(8).allSatisfy { !$0.accessibilitySummary.contains("Romania") })
    }
}
