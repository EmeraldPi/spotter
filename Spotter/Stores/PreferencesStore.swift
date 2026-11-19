import Foundation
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

    #if DEBUG
    /// Preview seeding: throwaway file so previews never touch real preferences.
    convenience init(previewPreferences: Preferences) {
        self.init(store: JSONFileStore(fileURL: URL.temporaryDirectory.appending(path: "spotter-preview-preferences.json")))
        preferences = previewPreferences
    }
    #endif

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
