import Foundation

/// Attributes parsed from an `#EXTINF` or `#EXTM3U` line.
struct Attributes {
    var tvgID: String?
    var tvgName: String?
    var logo: String?
    var group: String?
    var chno: String?
    var guideLists: [String] = []
    var displayName = ""
}
