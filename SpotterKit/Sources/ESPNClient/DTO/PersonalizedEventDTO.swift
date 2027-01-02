struct PersonalizedEventDTO: Decodable {
    let id: FlexibleString?
    let competitionId: FlexibleString?
    let competitionType: TennisCompetitionTypeDTO?
    let date: String?
    let name: String?
    let shortName: String?
    let status: String?
    let summary: String?
    let fullStatus: FullStatus?
    let broadcasts: LossyArray<HeaderBroadcastDTO>?
    let competitors: LossyArray<PersonalizedCompetitorDTO>?

    struct FullStatus: Decodable {
        let type: StatusType?
    }

    struct StatusType: Decodable {
        let state: String?
        let shortDetail: String?
        let detail: String?
    }
}
