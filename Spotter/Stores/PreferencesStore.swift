import Foundation
import Observation
import SpotterModels
import Storage

@MainActor @Observable
final class PreferencesStore {
    private(set) var preferences = Preferences()

    private(set) var saveProblem: String?

    @ObservationIgnored private let store: JSONFileStore<Preferences>
    @ObservationIgnored private var saveTask: Task<Void, Never>?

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

    /// Resolves once every save started so far has finished.
    func waitForSaves() async {
        await saveTask?.value
    }

    /// Serialized saves: each task waits for the previous one, then writes the *latest* preferences,
    /// so the last mutation always wins on disk.
    private func save() {
        let store = store
        let previous = saveTask
        saveTask = Task { [weak self] in
            await previous?.value
            guard let self else { return }
            let snapshot = self.preferences
            do {
                try await store.save(snapshot)
                self.saveProblem = nil
            } catch {
                self.saveProblem = "Couldn't save your preferences."
            }
        }
    }
}
