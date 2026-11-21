import Foundation
import SpotterModels
import Storage
import Testing
@testable import Spotter

/// The refresh-interval editors bind to `setChannelRefreshHours` / `setGuideRefreshHours`;
/// these tests drive the same setters one field at a time.
@MainActor
struct RefreshIntervalsEditingTests {
    private func fav(_ id: String) -> FavoriteTeam {
        FavoriteTeam(key: TeamKey(leagueID: "nba", teamID: id), displayName: id, abbreviation: id)
    }

    private func file() -> URL {
        URL.temporaryDirectory.appending(path: "SpotterTests-\(UUID().uuidString)", directoryHint: .isDirectory)
            .appending(path: "prefs.json")
    }

    private func seeded(_ file: URL) async -> PreferencesStore {
        let store = PreferencesStore(store: JSONFileStore(fileURL: file))
        store.toggleFavorite(fav("A"))
        store.toggleFavorite(fav("B"))
        store.setHidden(true, leagueID: "mlb")
        store.setLeagueOrder(["nba", "nfl"])
        store.setAppearance(.light)
        store.setRefreshIntervals(SourceRefreshIntervals(channelsHours: 12, guideHours: 6))
        await store.waitForSaves()
        return store
    }

    private func reload(_ file: URL) async throws -> Preferences {
        try #require(try await JSONFileStore<Preferences>(fileURL: file).load())
    }

    @Test func channelEditChangesOnlyChannels() async throws {
        let file = file()
        let store = await seeded(file)
        store.setChannelRefreshHours(30)
        await store.waitForSaves()
        let loaded = try await reload(file)
        #expect(loaded.refreshIntervals == SourceRefreshIntervals(channelsHours: 30, guideHours: 6))
        #expect(loaded.favoriteTeams == [fav("A"), fav("B")])
        #expect(loaded.hiddenLeagueIDs == ["mlb"])
        #expect(loaded.leagueOrder == ["nba", "nfl"])
        #expect(loaded.appearance == .light)
    }

    @Test func guideEditChangesOnlyGuide() async throws {
        let file = file()
        let store = await seeded(file)
        store.setGuideRefreshHours(3)
        await store.waitForSaves()
        let loaded = try await reload(file)
        #expect(loaded.refreshIntervals == SourceRefreshIntervals(channelsHours: 12, guideHours: 3))
        #expect(loaded.favoriteTeams == [fav("A"), fav("B")])
        #expect(loaded.hiddenLeagueIDs == ["mlb"])
        #expect(loaded.leagueOrder == ["nba", "nfl"])
    }

    @Test(arguments: [1, 168]) func channelBoundsAccepted(_ hours: Int) async throws {
        let file = file()
        let store = await seeded(file)
        store.setChannelRefreshHours(hours)
        await store.waitForSaves()
        #expect(try await reload(file).refreshIntervals == SourceRefreshIntervals(channelsHours: hours, guideHours: 6))
    }

    @Test(arguments: [1, 24]) func guideBoundsAccepted(_ hours: Int) async throws {
        let file = file()
        let store = await seeded(file)
        store.setGuideRefreshHours(hours)
        await store.waitForSaves()
        #expect(try await reload(file).refreshIntervals == SourceRefreshIntervals(channelsHours: 12, guideHours: hours))
    }

    @Test(arguments: [0, 169]) func invalidChannelEditorValueDefaultsPreservingGuide(_ bad: Int) async throws {
        let file = file()
        let store = await seeded(file)
        store.setChannelRefreshHours(bad)
        await store.waitForSaves()
        let loaded = try await reload(file)
        #expect(loaded.refreshIntervals == SourceRefreshIntervals(channelsHours: 24, guideHours: 6))
        #expect(loaded.favoriteTeams == [fav("A"), fav("B")])
        #expect(loaded.hiddenLeagueIDs == ["mlb"])
        #expect(loaded.leagueOrder == ["nba", "nfl"])
    }

    @Test(arguments: [0, 25]) func invalidGuideEditorValueDefaultsPreservingChannels(_ bad: Int) async throws {
        let file = file()
        let store = await seeded(file)
        store.setGuideRefreshHours(bad)
        await store.waitForSaves()
        let loaded = try await reload(file)
        #expect(loaded.refreshIntervals == SourceRefreshIntervals(channelsHours: 12, guideHours: 4))
        #expect(loaded.favoriteTeams == [fav("A"), fav("B")])
        #expect(loaded.hiddenLeagueIDs == ["mlb"])
        #expect(loaded.leagueOrder == ["nba", "nfl"])
    }
}
