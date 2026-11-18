struct GeoBroadcastDTO: Decodable {
    let type: Named?
    let market: Market?
    let media: Media?

    struct Named: Decodable {
        let shortName: String?
    }

    struct Market: Decodable {
        let type: String?
    }

    struct Media: Decodable {
        let shortName: String?
    }
}
