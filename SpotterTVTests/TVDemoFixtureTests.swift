import Foundation
import SpotterModels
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

    /// Mirrors `TVUI.noMatchGameID` (the UI target can't import app code).
    @Test func noMatchDemoGameIDIsStable() {
        let game = PreviewData.noMatchGame
        #expect(game.id == "401910006")
        #expect(PreviewData.matchResults[game.id]?.streamCount == 0)
    }

    /// Mirrors `TVUI.multiRowKind`: the first kind of the live game's results with at least two rows, whose second row
    /// is a channel other than the best one (the Watch target), so a test can tell the row's action from Watch's.
    @Test func liveGameHasANonBestRow() throws {
        let matches = try #require(PreviewData.matchResults["401910007"])
        let kind = try #require(MatchKind.allCases.first { matches.list($0).count >= 2 })
        #expect(kind == .broadcast)
        let rows = matches.list(kind)
        #expect(rows[1].channel.name == "ESPN HD")
        #expect(rows[1].channel.id != matches.best?.channel.id)
        #expect(rows[1].channel.name != matches.best?.channel.name)
    }
}
