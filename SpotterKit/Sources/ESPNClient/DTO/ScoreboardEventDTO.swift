struct ScoreboardEventDTO: Decodable {
    let id: FlexibleString?
    let date: String?
    let name: String?
    let shortName: String?
    let status: Status?
    let competitions: LossyArray<Competition>?

    struct Status: Decodable {
        let type: StatusType?
    }

    struct StatusType: Decodable {
        let state: String?
        let shortDetail: String?
        let detail: String?
    }

    struct Competition: Decodable {
        let status: Status?
        let competitors: LossyArray<ScoreboardCompetitorDTO>?
        let geoBroadcasts: LossyArray<GeoBroadcastDTO>?
        let broadcasts: LossyArray<LegacyBroadcast>?
    }

    struct LegacyBroadcast: Decodable {
        let market: String?
        let names: [String]?
    }
}
