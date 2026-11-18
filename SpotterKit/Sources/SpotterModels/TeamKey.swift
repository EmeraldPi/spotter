public struct TeamKey: Codable, Sendable, Hashable {
    public let leagueID: String
    public let teamID: String

    public init(leagueID: String, teamID: String) {
        self.leagueID = leagueID
        self.teamID = teamID
    }
}
