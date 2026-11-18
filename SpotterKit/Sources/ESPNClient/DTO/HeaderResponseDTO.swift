struct HeaderResponseDTO: Decodable {
    let sports: LossyArray<SportDTO>?

    struct SportDTO: Decodable {
        let slug: String?
        let leagues: LossyArray<LeagueDTO>?
    }

    struct LeagueDTO: Decodable {
        let slug: String?
        let name: String?
        let abbreviation: String?
        let events: LossyArray<HeaderEventDTO>?
    }
}
