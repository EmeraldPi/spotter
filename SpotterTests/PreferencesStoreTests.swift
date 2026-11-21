import Foundation
import Observation
import SpotterModels
import Storage
import Testing
@testable import Spotter

private final class Counter: @unchecked Sendable {
    nonisolated(unsafe) var value = 0
    func increment() { value += 1 }
}

@MainActor
struct PreferencesStoreTests {
    private let team = FavoriteTeam(key: TeamKey(leagueID: "nfl", teamID: "1"), displayName: "Team", abbreviation: "TM")

    private func tempDirectory() -> URL {
        URL.temporaryDirectory.appending(path: "SpotterTests-\(UUID().uuidString)", directoryHint: .isDirectory)
    }

    @Test func rapidTogglesEndWithLastStateOnDisk() async throws {
        let file = tempDirectory().appending(path: "prefs.json")
        let store = PreferencesStore(store: JSONFileStore(fileURL: file))
        for _ in 0..<5 { store.toggleFavorite(team) }   // odd count → favorited
        store.setHidden(true, leagueID: "nba")
        store.setHidden(false, leagueID: "nba")
        store.setHidden(true, leagueID: "mlb")
        await store.waitForSaves()

        let onDisk = try #require(try await JSONFileStore<Preferences>(fileURL: file).load())
        #expect(onDisk == store.preferences)
        #expect(onDisk.isFavorite(team.key))
        #expect(onDisk.hiddenLeagueIDs == ["mlb"])
        #expect(store.saveProblem == nil)
    }

    private func fav(_ id: String) -> FavoriteTeam {
        FavoriteTeam(key: TeamKey(leagueID: "nba", teamID: id), displayName: id, abbreviation: id)
    }

    private func seededStore(file: URL, channels: Int = 12, guide: Int = 6) async -> PreferencesStore {
        let store = PreferencesStore(store: JSONFileStore(fileURL: file))
        store.toggleFavorite(fav("A"))
        store.toggleFavorite(fav("B"))
        store.setLeagueOrder(["nba", "nfl"])
        store.setRefreshIntervals(SourceRefreshIntervals(channelsHours: channels, guideHours: guide))
        await store.waitForSaves()
        return store
    }

    private func reload(_ file: URL) async throws -> Preferences {
        try #require(try await JSONFileStore<Preferences>(fileURL: file).load())
    }

    @Test func mixedEditsPersistLatestSnapshot() async throws {
        let file = tempDirectory().appending(path: "prefs.json")
        let store = PreferencesStore(store: JSONFileStore(fileURL: file))
        for id in ["A", "B", "C"] { store.toggleFavorite(fav(id)) }
        store.reorderFavorites([fav("C").key, fav("A").key])
        store.removeFavorite(fav("A").key)
        store.setHidden(true, leagueID: "nba")
        store.setHidden(true, leagueID: "mlb")
        store.setHidden(false, leagueID: "nba")
        store.setLeagueOrder(["nfl", "nba", "nfl"])
        store.setAppearance(.dark)
        store.setChannelRefreshHours(12)
        store.setGuideRefreshHours(6)
        await store.waitForSaves()

        let expected = Preferences(
            favoriteTeams: [fav("C"), fav("B")], hiddenLeagueIDs: ["mlb"], leagueOrder: ["nfl", "nba"],
            appearance: .dark, refreshIntervals: SourceRefreshIntervals(channelsHours: 12, guideHours: 6))
        #expect(store.preferences == expected)
        #expect(try await reload(file) == expected)
    }

    @Test func channelEditPreservesGuideAndFavorites() async throws {
        let file = tempDirectory().appending(path: "prefs.json")
        let store = await seededStore(file: file)
        store.setChannelRefreshHours(48)
        await store.waitForSaves()
        let loaded = try await reload(file)
        #expect(loaded.refreshIntervals == SourceRefreshIntervals(channelsHours: 48, guideHours: 6))
        #expect(loaded.favoriteTeams == [fav("A"), fav("B")])
        for hours in [1, 168] {
            store.setChannelRefreshHours(hours)
            #expect(store.preferences.refreshIntervals.channelsHours == hours)
        }
    }

    @Test func guideEditPreservesChannelsAndOrder() async throws {
        let file = tempDirectory().appending(path: "prefs.json")
        let store = await seededStore(file: file)
        store.setGuideRefreshHours(2)
        await store.waitForSaves()
        let loaded = try await reload(file)
        #expect(loaded.refreshIntervals == SourceRefreshIntervals(channelsHours: 12, guideHours: 2))
        #expect(loaded.leagueOrder == ["nba", "nfl"])
        for hours in [1, 24] {
            store.setGuideRefreshHours(hours)
            #expect(store.preferences.refreshIntervals.guideHours == hours)
        }
    }

    @Test(arguments: [0, 169]) func invalidChannelEditDefaultsPreservingGuide(_ bad: Int) async throws {
        let file = tempDirectory().appending(path: "prefs.json")
        let store = await seededStore(file: file)
        store.setChannelRefreshHours(bad)
        await store.waitForSaves()
        let loaded = try await reload(file)
        #expect(loaded.refreshIntervals == SourceRefreshIntervals(channelsHours: 24, guideHours: 6))
        #expect(loaded.favoriteTeams == [fav("A"), fav("B")])
        #expect(loaded.leagueOrder == ["nba", "nfl"])
    }

    @Test(arguments: [0, 25]) func invalidGuideEditDefaultsPreservingChannels(_ bad: Int) async throws {
        let file = tempDirectory().appending(path: "prefs.json")
        let store = await seededStore(file: file)
        store.setGuideRefreshHours(bad)
        await store.waitForSaves()
        let loaded = try await reload(file)
        #expect(loaded.refreshIntervals == SourceRefreshIntervals(channelsHours: 12, guideHours: 4))
        #expect(loaded.favoriteTeams == [fav("A"), fav("B")])
    }

    @Test func equalReassignmentIsObservationNoOp() async {
        let store = PreferencesStore(store: JSONFileStore(fileURL: tempDirectory().appending(path: "prefs.json")))
        store.setAppearance(.dark)
        store.setRefreshIntervals(SourceRefreshIntervals(channelsHours: 12, guideHours: 6))
        store.setLeagueOrder(["nba"])
        await store.waitForSaves()

        let fired = Counter()
        withObservationTracking {
            _ = store.preferences
        } onChange: { fired.increment() }
        store.setAppearance(.dark)
        store.setRefreshIntervals(SourceRefreshIntervals(channelsHours: 12, guideHours: 6))
        store.setChannelRefreshHours(12)
        store.setGuideRefreshHours(6)
        store.setLeagueOrder(["nba"])
        store.reorderFavorites([fav("zzz").key])
        store.removeFavorite(fav("zzz").key)
        store.setHidden(false, leagueID: "nope")
        #expect(fired.value == 0)

        store.setAppearance(.light)
        #expect(fired.value == 1)
    }

    @Test func failingStoreSetsProblemAndNextSuccessClearsIt() async throws {
        let directory = tempDirectory()
        // A regular file where the parent directory must go makes every save fail.
        try Data().write(to: directory)
        let store = PreferencesStore(store: JSONFileStore(fileURL: directory.appending(path: "prefs.json")))

        store.toggleFavorite(team)
        await store.waitForSaves()
        #expect(store.saveProblem != nil)

        try FileManager.default.removeItem(at: directory)
        store.setHidden(true, leagueID: "nba")
        await store.waitForSaves()
        #expect(store.saveProblem == nil)
    }
}
