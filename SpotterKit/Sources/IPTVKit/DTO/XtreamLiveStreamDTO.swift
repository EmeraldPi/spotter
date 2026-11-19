import Foundation

struct XtreamLiveStreamDTO: Decodable, Sendable {
    let num: XtreamFlexibleString?
    let name: XtreamFlexibleString?
    let streamType: XtreamFlexibleString?
    let streamID: XtreamFlexibleString?
    let streamIcon: XtreamFlexibleString?
    let epgChannelID: XtreamFlexibleString?
    let categoryID: XtreamFlexibleString?

    enum CodingKeys: String, CodingKey {
        case num, name
        case streamType = "stream_type"
        case streamID = "stream_id"
        case streamIcon = "stream_icon"
        case epgChannelID = "epg_channel_id"
        case categoryID = "category_id"
    }
}
