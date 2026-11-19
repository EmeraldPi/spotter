import Foundation

struct XtreamCategoryDTO: Decodable, Sendable {
    let categoryID: XtreamFlexibleString?
    let categoryName: XtreamFlexibleString?

    enum CodingKeys: String, CodingKey {
        case categoryID = "category_id"
        case categoryName = "category_name"
    }
}
