import Foundation
import SpotterFeed
import SpotterModels
import SwiftUI

/// Maps SwiftUI list offsets onto the identity-based `PreferencesStore` edits.
/// Views call these in one-line closures so the mapping stays unit-tested.
@MainActor
enum SettingsEditActions {
    static func moveFavorites(fromOffsets source: IndexSet, toOffset destination: Int, store: PreferencesStore) {
        var keys = store.preferences.favoriteTeams.map(\.key)
        keys.move(fromOffsets: source, toOffset: destination)
        store.reorderFavorites(keys)
    }

    /// Captures every key before mutating, so earlier removals can't shift later offsets.
    static func removeFavorites(at offsets: IndexSet, store: PreferencesStore) {
        let teams = store.preferences.favoriteTeams
        let keys = offsets.filter { teams.indices.contains($0) }.map { teams[$0].key }
        for key in keys { store.removeFavorite(key) }
    }

    /// Reorders the full projection (saved IDs, including absent leagues, then new schedule leagues).
    static func moveLeagues(fromOffsets source: IndexSet, toOffset destination: Int, games: [Game], store: PreferencesStore) {
        var ids = SettingsCatalog.orderedLeagues(games: games, preferences: store.preferences).map(\.id)
        ids.move(fromOffsets: source, toOffset: destination)
        store.setLeagueOrder(ids)
    }

    static func unhideLeague(_ id: String, store: PreferencesStore) {
        store.setHidden(false, leagueID: id)
    }
}
