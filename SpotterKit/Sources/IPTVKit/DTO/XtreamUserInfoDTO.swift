import Foundation

struct XtreamUserInfoDTO: Decodable, Sendable {
    let auth: XtreamFlexibleString?
    let status: XtreamFlexibleString?
    let expDate: XtreamFlexibleString?
    let activeCons: XtreamFlexibleString?
    let maxConnections: XtreamFlexibleString?
    let allowedOutputFormats: [XtreamFlexibleString]?

    enum CodingKeys: String, CodingKey {
        case auth, status
        case expDate = "exp_date"
        case activeCons = "active_cons"
        case maxConnections = "max_connections"
        case allowedOutputFormats = "allowed_output_formats"
    }

    struct Response: Decodable, Sendable {
        let userInfo: XtreamUserInfoDTO?

        enum CodingKeys: String, CodingKey { case userInfo = "user_info" }

        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            userInfo = try? container.decodeIfPresent(XtreamUserInfoDTO.self, forKey: .userInfo)
        }
    }
}
