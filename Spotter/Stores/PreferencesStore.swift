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
    /// Preview seeding: a unique throwaway file per instance, so previews and demos never touch real preferences
    /// or each other.
    convenience init(previewPreferences: Preferences) {
        self.init(store: JSONFileStore(
            fileURL: URL.temporaryDirectory.appending(path: "spotter-preview-preferences-\(UUID().uuidString).json")))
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
        changed()
    }

    func setHidden(_ hidden: Bool, leagueID: String) {
        guard preferences.hiddenLeagueIDs.contains(leagueID) != hidden else { return }
        preferences.setHidden(hidden, leagueID: leagueID)
        changed()
    }

    func removeFavorite(_ key: TeamKey) {
        guard preferences.isFavorite(key) else { return }
        preferences.removeFavorite(key)
        changed()
    }

    func reorderFavorites(_ keys: [TeamKey]) {
        edit { $0.reorderFavorites(keys) }
    }

    func setLeagueOrder(_ ids: [String]) {
        edit { $0.setLeagueOrder(ids) }
    }

    func setAppearance(_ value: AppearancePreference) {
        guard preferences.appearance != value else { return }
        preferences.appearance = value
        changed()
    }

    func setRefreshIntervals(_ value: SourceRefreshIntervals) {
        guard preferences.refreshIntervals != value else { return }
        preferences.refreshIntervals = value
        changed()
    }

    /// Invalid hours default this field only (never clamped); the guide value is kept.
    func setChannelRefreshHours(_ hours: Int) {
        setRefreshIntervals(SourceRefreshIntervals(
            channelsHours: hours, guideHours: preferences.refreshIntervals.guideHours))
    }

    /// Invalid hours default this field only (never clamped); the channel value is kept.
    func setGuideRefreshHours(_ hours: Int) {
        setRefreshIntervals(SourceRefreshIntervals(
            channelsHours: preferences.refreshIntervals.channelsHours, guideHours: hours))
    }

    /// Applies a pure edit to a copy; publishes and saves only when it changed something.
    private func edit(_ change: (inout Preferences) -> Void) {
        var copy = preferences
        change(&copy)
        guard copy != preferences else { return }
        preferences = copy
        changed()
    }

    /// Fired once per accepted user edit (never for `load()` or `applySynced`), after the in-memory change.
    @ObservationIgnored var onLocalChange: (@MainActor (Preferences) -> Void)?

    /// Applies preferences merged by sync. Task 9 must wire the coordinator only AFTER `load()` finishes: an
    /// earlier apply would be overwritten by the loaded file. Guarded: an equal value publishes and saves nothing. Never fires
    /// `onLocalChange`, so a synced apply cannot echo back.
    func applySynced(_ synced: Preferences) {
        guard synced != preferences else { return }
        preferences = synced
        save()
    }

    private func changed() {
        save()
        onLocalChange?(preferences)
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
