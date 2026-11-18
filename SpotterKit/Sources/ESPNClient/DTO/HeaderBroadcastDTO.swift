struct HeaderBroadcastDTO: Decodable {
    let name: String?
    let shortName: String?
    let callLetters: String?
    let slug: String?
    let type: String?
    let isNational: Bool?
    let priority: Int?
}
