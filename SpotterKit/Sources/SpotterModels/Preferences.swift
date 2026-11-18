public struct Preferences: Codable, Sendable, Hashable {
    public var favoriteTeams: [FavoriteTeam]
    public var hiddenLeagueIDs: Set<String>
    public var leagueOrder: [String]

    public init(favoriteTeams: [FavoriteTeam] = [], hiddenLeagueIDs: Set<String> = [], leagueOrder: [String] = []) {
        self.favoriteTeams = favoriteTeams
        self.hiddenLeagueIDs = hiddenLeagueIDs
        self.leagueOrder = leagueOrder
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

    public mutating func setHidden(_ hidden: Bool, leagueID: String) {
        if hidden {
            hiddenLeagueIDs.insert(leagueID)
        } else {
            hiddenLeagueIDs.remove(leagueID)
        }
    }
}
