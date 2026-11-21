public struct Preferences: Codable, Sendable, Hashable {
    public var favoriteTeams: [FavoriteTeam]
    public var hiddenLeagueIDs: Set<String>
    public var leagueOrder: [String]
    public var appearance: AppearancePreference
    public var refreshIntervals: SourceRefreshIntervals

    public init(
        favoriteTeams: [FavoriteTeam] = [],
        hiddenLeagueIDs: Set<String> = [],
        leagueOrder: [String] = [],
        appearance: AppearancePreference = .system,
        refreshIntervals: SourceRefreshIntervals = .init()
    ) {
        self.favoriteTeams = favoriteTeams
        self.hiddenLeagueIDs = hiddenLeagueIDs
        self.leagueOrder = leagueOrder
        self.appearance = appearance
        self.refreshIntervals = refreshIntervals
    }

    private enum CodingKeys: String, CodingKey {
        case favoriteTeams, hiddenLeagueIDs, leagueOrder, appearance, refreshIntervals
    }

    /// Tolerant: files written before Phase 5 (or with damaged new fields) keep
    /// every legacy collection; each missing/invalid field defaults on its own.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        favoriteTeams = try container.decodeIfPresent([FavoriteTeam].self, forKey: .favoriteTeams) ?? []
        hiddenLeagueIDs = try container.decodeIfPresent(Set<String>.self, forKey: .hiddenLeagueIDs) ?? []
        leagueOrder = try container.decodeIfPresent([String].self, forKey: .leagueOrder) ?? []
        appearance = (try? container.decode(AppearancePreference.self, forKey: .appearance)) ?? .system
        refreshIntervals = (try? container.decode(SourceRefreshIntervals.self, forKey: .refreshIntervals)) ?? SourceRefreshIntervals()
    }

    public func isFavorite(_ key: TeamKey) -> Bool {
        favoriteTeams.contains { $0.key == key }
    }

    public mutating func toggleFavorite(_ team: FavoriteTeam) {
        if let index = favoriteTeams.firstIndex(where: { $0.key == team.key }) {
            favoriteTeams.remove(at: index)
        } else {
            favoriteTeams.append(team)
        }
    }

    public mutating func removeFavorite(_ key: TeamKey) {
        favoriteTeams.removeAll { $0.key == key }
    }

    /// Known unique keys first (in the given order), then any omitted favorites
    /// unchanged. Unknown keys are ignored; nothing is ever dropped.
    public mutating func reorderFavorites(_ keys: [TeamKey]) {
        var byKey: [TeamKey: FavoriteTeam] = [:]
        for team in favoriteTeams where byKey[team.key] == nil { byKey[team.key] = team }
        var placed = Set<TeamKey>()
        var result: [FavoriteTeam] = []
        for key in keys {
            if let team = byKey[key], placed.insert(key).inserted { result.append(team) }
        }
        for team in favoriteTeams where !placed.contains(team.key) { result.append(team) }
        if result != favoriteTeams { favoriteTeams = result }
    }

    /// Deduplicated provided IDs first, then existing omitted IDs in their previous order
    /// (IDs absent from today's schedule are preserved).
    public mutating func setLeagueOrder(_ ids: [String]) {
        var seen = Set<String>()
        var result: [String] = []
        for id in ids where seen.insert(id).inserted { result.append(id) }
        for id in leagueOrder where seen.insert(id).inserted { result.append(id) }
        if result != leagueOrder { leagueOrder = result }
    }

    public mutating func setHidden(_ hidden: Bool, leagueID: String) {
        if hidden {
            hiddenLeagueIDs.insert(leagueID)
        } else {
            hiddenLeagueIDs.remove(leagueID)
        }
    }
}
