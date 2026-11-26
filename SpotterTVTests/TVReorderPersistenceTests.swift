import Foundation
import SpotterFeed
import SpotterModels
import Storage
import Testing
@testable import SpotterTV

/// The TV Move/Remove controls go through the shared identity-based edit seam; these prove the persisted result with temporary
/// files and fabricated schedules (no remote, no SwiftUI). `SettingsEditingTests` on iOS pins the seam itself.
@MainActor @Suite struct TVReorderPersistenceTests {
    private func file() -> URL {
        URL.temporaryDirectory.appending(path: "SpotterTV-Reorder-\(UUID().uuidString)", directoryHint: .isDirectory)
            .appending(path: "prefs.json")
    }

    private func fav(_ id: String) -> FavoriteTeam {
        FavoriteTeam(key: TeamKey(leagueID: "nba", teamID: id), displayName: id, abbreviation: id)
    }

    private func reload(_ file: URL) async throws -> Preferences {
        try #require(try await JSONFileStore<Preferences>(fileURL: file).load())
    }

    private func league(_ slug: String) -> League {
        League(id: "basketball/\(slug)", sport: .basketball, slug: slug, name: slug.uppercased(), abbreviation: slug)
    }

    private func game(_ id: String, league: League) -> Game {
        let base = PreviewData.games[0]
        return Game(
            id: id, league: league, startDate: .now, name: id, shortName: id,
            status: GameStatus(state: .scheduled, shortDetail: "", detail: ""),
            away: base.away, home: base.home, broadcasts: [])
    }

    private func apply(_ move: TVReorderStep.Move?, favorites store: PreferencesStore) {
        guard let move else { return }
        SettingsEditActions.moveFavorites(fromOffsets: move.source, toOffset: move.destination, store: store)
    }

    @Test func favoritesMoveDownThenUpRoundTrips() async throws {
        let file = file()
        let store = PreferencesStore(store: JSONFileStore(fileURL: file))
        for id in ["A", "B", "C"] { store.toggleFavorite(fav(id)) }

        apply(TVReorderStep.move(0, .down, count: 3), favorites: store)
        await store.waitForSaves()
        #expect(try await reload(file).favoriteTeams.map(\.key.teamID) == ["B", "A", "C"])

        apply(TVReorderStep.move(1, .up, count: 3), favorites: store)
        await store.waitForSaves()
        #expect(try await reload(file).favoriteTeams.map(\.key.teamID) == ["A", "B", "C"])
    }

    @Test func removeFavoriteKeepsTheOthersInOrder() async throws {
        let file = file()
        let store = PreferencesStore(store: JSONFileStore(fileURL: file))
        for id in ["A", "B", "C"] { store.toggleFavorite(fav(id)) }

        SettingsEditActions.removeFavorites(at: IndexSet(integer: 1), store: store)
        await store.waitForSaves()
        #expect(try await reload(file).favoriteTeams.map(\.key.teamID) == ["A", "C"])
    }

    @Test func edgeMoveNeverFreezesTheAutomaticLeagueOrder() async throws {
        let file = file()
        let store = PreferencesStore(store: JSONFileStore(fileURL: file))
        let games = [game("a1", league: league("a")), game("b1", league: league("b"))]

        // The first row has no "up": no move exists, so nothing is called and the automatic order stays automatic.
        let move = TVReorderStep.move(0, .up, count: SettingsCatalog.orderedLeagues(games: games, preferences: store.preferences).count)
        #expect(move == nil)
        if let move {
            SettingsEditActions.moveLeagues(fromOffsets: move.source, toOffset: move.destination, games: games, store: store)
        }
        await store.waitForSaves()
        #expect(store.preferences.leagueOrder.isEmpty)
        #expect(FileManager.default.fileExists(atPath: file.path()) == false)
    }

    @Test func leagueMoveKeepsAbsentSavedIDs() async throws {
        let file = file()
        let store = PreferencesStore(store: JSONFileStore(fileURL: file))
        let l1 = league("l1"), l2 = league("l2")
        store.setLeagueOrder(["absent/league", l1.id, l2.id])
        await store.waitForSaves()
        let games = [game("g1", league: l1), game("g2", league: l2)]

        // L2 is the third row of the saved projection (absent league first): Move up swaps it with L1.
        let rows = SettingsCatalog.orderedLeagues(games: games, preferences: store.preferences).map(\.id)
        let index = try #require(rows.firstIndex(of: l2.id))
        let move = try #require(TVReorderStep.move(index, .up, count: rows.count))
        SettingsEditActions.moveLeagues(fromOffsets: move.source, toOffset: move.destination, games: games, store: store)
        await store.waitForSaves()

        let saved = try await reload(file).leagueOrder
        #expect(saved.contains("absent/league"))
        #expect(saved.firstIndex(of: l2.id)! < saved.firstIndex(of: l1.id)!)
    }

    @Test func stepperRoutesThroughTheSetterAndKeepsTheSibling() async throws {
        let file = file()
        let store = PreferencesStore(store: JSONFileStore(fileURL: file))
        let stepped = TVHourStepper.stepped(24, by: 1, in: SourceRefreshIntervals.channelsHoursRange)
        store.setChannelRefreshHours(stepped)
        await store.waitForSaves()

        let reloaded = try await reload(file).refreshIntervals
        #expect(reloaded.channelsHours == 25)
        #expect(reloaded.guideHours == 4)
    }
}
