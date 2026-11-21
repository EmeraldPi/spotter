import Foundation
import SpotterFeed
import SpotterModels
import Storage
import Testing
@testable import Spotter

/// Exercises the offset→identity action seam with temporary files and fabricated schedules.
/// These do not simulate SwiftUI drag/delete gestures.
@MainActor
struct SettingsEditingTests {
    private func file() -> URL {
        URL.temporaryDirectory.appending(path: "SpotterTests-\(UUID().uuidString)", directoryHint: .isDirectory)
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

    private func game(_ id: String, league: League, start: Date) -> Game {
        let base = PreviewData.games[0]
        return Game(
            id: id, league: league, startDate: start, name: id, shortName: id,
            status: GameStatus(state: .scheduled, shortDetail: "", detail: ""),
            away: base.away, home: base.home, broadcasts: [])
    }

    @Test func reorderingThenRemovingFavoritesSurvivesReload() async throws {
        let file = file()
        let store = PreferencesStore(store: JSONFileStore(fileURL: file))
        for id in ["A", "B", "C", "D"] { store.toggleFavorite(fav(id)) }

        SettingsEditActions.moveFavorites(fromOffsets: IndexSet(integer: 3), toOffset: 0, store: store)
        #expect(store.preferences.favoriteTeams.map(\.key.teamID) == ["D", "A", "B", "C"])

        SettingsEditActions.removeFavorites(at: IndexSet([0, 2]), store: store)
        await store.waitForSaves()

        #expect(store.preferences.favoriteTeams.map(\.key.teamID) == ["A", "C"])
        #expect(try await reload(file).favoriteTeams.map(\.key.teamID) == ["A", "C"])
    }

    @Test func unhideAbsentLeagueChangesHomePreferences() async throws {
        let file = file()
        let store = PreferencesStore(store: JSONFileStore(fileURL: file))
        store.setHidden(true, leagueID: "absent/league")
        store.setHidden(true, leagueID: "other/league")

        SettingsEditActions.unhideLeague("absent/league", store: store)
        await store.waitForSaves()

        #expect(try await reload(file).hiddenLeagueIDs == ["other/league"])
        #expect(store.preferences.hiddenLeagueIDs == ["other/league"])
    }

    @Test func noOpLeagueMoveKeepsAutomaticOrderAndRealMovePersists() async throws {
        let file = file()
        let store = PreferencesStore(store: JSONFileStore(fileURL: file))
        let calendar = Calendar.current
        let today = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: .now) ?? .now
        let games = [
            game("a1", league: league("a"), start: today), game("b1", league: league("b"), start: today),
            game("b2", league: league("b"), start: today),
        ]

        // Moving row 0 to offset 0 or 1 changes nothing.
        SettingsEditActions.moveLeagues(fromOffsets: IndexSet(integer: 0), toOffset: 0, games: games, store: store)
        SettingsEditActions.moveLeagues(fromOffsets: IndexSet(integer: 0), toOffset: 1, games: games, store: store)
        await store.waitForSaves()
        #expect(store.preferences.leagueOrder.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: file.path()))

        // Automatic order is b (2 games), a; moving a to the front is real.
        SettingsEditActions.moveLeagues(fromOffsets: IndexSet(integer: 1), toOffset: 0, games: games, store: store)
        await store.waitForSaves()
        #expect(try await reload(file).leagueOrder == ["basketball/a", "basketball/b"])
    }

    @Test func leagueReorderIncludesAbsentIDs() async throws {
        let file = file()
        let store = PreferencesStore(store: JSONFileStore(fileURL: file))
        store.setLeagueOrder(["basketball/a", "basketball/gone", "basketball/b"])

        let calendar = Calendar.current
        let now = calendar.date(bySettingHour: 8, minute: 0, second: 0, of: .now) ?? .now
        let today = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: now) ?? now
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: today) ?? today
        let a = league("a"), b = league("b"), c = league("c")
        let games = [
            game("a1", league: a, start: today), game("b1", league: b, start: today),
            game("c1", league: c, start: today), game("a2", league: a, start: tomorrow),
            game("b2", league: b, start: tomorrow), game("c2", league: c, start: tomorrow),
        ]
        // Projection: a, gone, b, c — move c to the front.
        #expect(SettingsCatalog.orderedLeagues(games: games, preferences: store.preferences).map(\.id)
            == ["basketball/a", "basketball/gone", "basketball/b", "basketball/c"])
        SettingsEditActions.moveLeagues(fromOffsets: IndexSet(integer: 3), toOffset: 0, games: games, store: store)
        await store.waitForSaves()

        let expected = ["basketball/c", "basketball/a", "basketball/gone", "basketball/b"]
        let saved = try await reload(file)
        #expect(saved.leagueOrder == expected)
        for day in ScheduleDay.allCases {
            let feed = HomeFeedBuilder.build(
                games: games, day: day, filter: FeedFilter(), preferences: saved, now: now, calendar: calendar)
            #expect(feed.rows.map(\.id) == ["basketball/c", "basketball/a", "basketball/b"])
        }
    }
}
