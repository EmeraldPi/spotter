struct ScoreboardCompetitorDTO: Decodable {
    let id: FlexibleString?
    let homeAway: String?
    let score: FlexibleString?
    let team: Team?

    struct Team: Decodable {
        let id: FlexibleString?
        let location: String?
        let name: String?
        let abbreviation: String?
        let displayName: String?
        let shortDisplayName: String?
        let color: String?
        let alternateColor: String?
        let logo: String?
    }
}
