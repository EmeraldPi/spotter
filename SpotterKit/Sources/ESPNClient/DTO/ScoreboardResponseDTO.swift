struct ScoreboardResponseDTO: Decodable {
    let leagues: LossyArray<LeagueDTO>?
    let events: LossyArray<ScoreboardEventDTO>?

    struct LeagueDTO: Decodable {
        let slug: String?
        let name: String?
        let abbreviation: String?
    }
}
