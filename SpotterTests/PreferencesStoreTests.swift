import Foundation
import SpotterModels
import Storage
import Testing
@testable import Spotter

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
