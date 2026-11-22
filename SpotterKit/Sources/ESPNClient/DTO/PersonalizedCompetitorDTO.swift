/// Flat competitor of the personalized scoreboard. The payload has no `name`/`shortName`, and `winner` is unused.
struct PersonalizedCompetitorDTO: Decodable {
    let id: FlexibleString?
    let homeAway: String?
    let displayName: String?
    let shortDisplayName: String?
    let abbreviation: String?
    let location: String?
    let color: String?
    let alternateColor: String?
    let score: FlexibleString?
    let logo: String?
    let logoDark: String?
}
