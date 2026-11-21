import Foundation
import SpotterModels

/// Read-only projections of league preferences for Settings. Never mutates or prunes persistence.
public enum SettingsCatalog {
    /// All hidden league IDs (even ones with no games), by localized-standard name then id.
    public static func hiddenLeagues(games: [Game], preferences: Preferences) -> [SettingsLeagueItem] {
        let names = leagueNames(games)
        return preferences.hiddenLeagueIDs
            .map { SettingsLeagueItem(id: $0, name: names[$0] ?? $0) }
            .sorted { a, b in
                switch a.name.localizedStandardCompare(b.name) {
                case .orderedAscending: true
                case .orderedDescending: false
                case .orderedSame: a.id < b.id
                }
            }
    }

    /// Saved order first (including absent IDs), then new schedule leagues by game count
    /// descending, then name, then id — the `HomeFeedBuilder` default comparator.
    public static func orderedLeagues(games: [Game], preferences: Preferences) -> [SettingsLeagueItem] {
        var seenGames = Set<String>()
        var counts: [String: Int] = [:]
        var leagues: [String: League] = [:]
        for game in games where seenGames.insert(game.id).inserted {
            counts[game.league.id, default: 0] += 1
            if leagues[game.league.id] == nil { leagues[game.league.id] = game.league }
        }

        var seen = Set<String>()
        var items: [SettingsLeagueItem] = []
        for id in preferences.leagueOrder where seen.insert(id).inserted {
            items.append(SettingsLeagueItem(id: id, name: leagues[id]?.name ?? id))
        }
        let fresh = leagues.values.filter { !seen.contains($0.id) }.sorted { a, b in
            let ca = counts[a.id] ?? 0, cb = counts[b.id] ?? 0
            if ca != cb { return ca > cb }
            if a.name != b.name { return a.name < b.name }
            return a.id < b.id
        }
        items += fresh.map { SettingsLeagueItem(id: $0.id, name: $0.name) }
        return items
    }

    private static func leagueNames(_ games: [Game]) -> [String: String] {
        var names: [String: String] = [:]
        var seenGames = Set<String>()
        for game in games where seenGames.insert(game.id).inserted {
            if names[game.league.id] == nil { names[game.league.id] = game.league.name }
        }
        return names
    }
}
