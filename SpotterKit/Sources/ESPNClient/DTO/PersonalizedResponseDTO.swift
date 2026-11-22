/// Envelope of `site.api.espn.com/apis/personalized/v2/scoreboard/header`: `sports[].leagues[].events[]`.
struct PersonalizedResponseDTO: Decodable {
    let sports: LossyArray<SportDTO>?

    struct SportDTO: Decodable {
        let slug: String?
        let leagues: LossyArray<LeagueDTO>?
    }

    struct LeagueDTO: Decodable {
        let slug: String?
        let name: String?
        let abbreviation: String?
        let events: LossyArray<PersonalizedEventDTO>?
    }
}
