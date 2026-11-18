import Observation
import SpotterModels
import Storage

@MainActor @Observable
final class PreferencesStore {
    private(set) var preferences = Preferences()

    @ObservationIgnored private let store: JSONFileStore<Preferences>

    init(store: JSONFileStore<Preferences> = JSONFileStore(fileURL: StorageLocation.preferencesFile)) {
        self.store = store
    }

    func load() async {
        if let loaded = try? await store.load() {
            preferences = loaded
        }
    }

    func toggleFavorite(_ team: FavoriteTeam) {
        preferences.toggleFavorite(team)
        save()
    }

    func setHidden(_ hidden: Bool, leagueID: String) {
        preferences.setHidden(hidden, leagueID: leagueID)
        save()
    }

    private func save() {
        let snapshot = preferences
        let store = store
        Task { try? await store.save(snapshot) }
    }
}
