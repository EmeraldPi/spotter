import Foundation
import Observation
import SpotterModels
import Storage
import Testing
@testable import Spotter

@MainActor
private final class Recorder<T> {
    var values: [T] = []
    var count: Int { values.count }
}

@MainActor
struct PreferencesSyncHookTests {
    private func file() -> URL {
        URL.temporaryDirectory.appending(path: "SpotterTests-\(UUID().uuidString)/prefs.json")
    }

    private func fav(_ id: String) -> FavoriteTeam {
        FavoriteTeam(key: TeamKey(leagueID: "nba", teamID: id), displayName: id, abbreviation: id)
    }

    @Test func everyAcceptedUserEditFiresOnLocalChangeOnce() async {
        let store = PreferencesStore(store: JSONFileStore(fileURL: file()))
        let seen = Recorder<Preferences>()
        store.onLocalChange = { seen.values.append($0) }

        store.toggleFavorite(fav("A"))
        #expect(seen.count == 1)
        store.setHidden(true, leagueID: "nba")
        #expect(seen.count == 2)
        store.setAppearance(.dark)
        #expect(seen.count == 3)
        store.setChannelRefreshHours(12)
        #expect(seen.count == 4)
        store.reorderFavorites([fav("A").key])      // no change
        store.setHidden(true, leagueID: "nba")      // no change
        store.setAppearance(.dark)                  // no change
        #expect(seen.count == 4)
        store.removeFavorite(fav("A").key)
        #expect(seen.count == 5)
        #expect(seen.values.last == store.preferences)
        await store.waitForSaves()
    }

    @Test func applySyncedAppliesSavesAndNeverFiresOnLocalChange() async throws {
        let url = file()
        let store = PreferencesStore(store: JSONFileStore(fileURL: url))
        let seen = Recorder<Preferences>()
        store.onLocalChange = { seen.values.append($0) }
        var incoming = Preferences()
        incoming.appearance = .light
        incoming.toggleFavorite(fav("Z"))

        store.applySynced(incoming)
        await store.waitForSaves()

        #expect(store.preferences == incoming)
        #expect(seen.count == 0)
        #expect(try await JSONFileStore<Preferences>(fileURL: url).load() == incoming)
    }

    @Test func equalApplySyncedPublishesAndSavesNothing() async throws {
        let url = file()
        let store = PreferencesStore(store: JSONFileStore(fileURL: url))
        let changed = Recorder<Bool>()
        withObservationTracking {
            _ = store.preferences
            _ = store.saveProblem
        } onChange: { MainActor.assumeIsolated { changed.values.append(true) } }

        store.applySynced(store.preferences)
        await store.waitForSaves()

        #expect(changed.count == 0)
        #expect(!FileManager.default.fileExists(atPath: url.path(percentEncoded: false)))
    }

    @Test func loadDoesNotFireOnLocalChange() async {
        let url = file()
        let seeded = PreferencesStore(store: JSONFileStore(fileURL: url))
        seeded.setAppearance(.dark)
        await seeded.waitForSaves()

        let store = PreferencesStore(store: JSONFileStore(fileURL: url))
        let seen = Recorder<Preferences>()
        store.onLocalChange = { seen.values.append($0) }
        await store.load()
        #expect(store.preferences.appearance == .dark)
        #expect(seen.count == 0)
    }
}
