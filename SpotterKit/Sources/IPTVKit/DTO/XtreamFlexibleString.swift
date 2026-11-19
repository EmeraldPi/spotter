import Foundation

/// Decodes strings, ints, doubles and bools into a trimmed string; null, empty or unsupported values become nil.
struct XtreamFlexibleString: Decodable, Sendable {
    let value: String?

    init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            value = nil
        } else if let string = try? container.decode(String.self) {
            let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
            value = trimmed.isEmpty ? nil : trimmed
        } else if let int = try? container.decode(Int64.self) {
            value = String(int)
        } else if let double = try? container.decode(Double.self) {
            value = Int64(exactly: double).map(String.init)
        } else if let bool = try? container.decode(Bool.self) {
            value = bool ? "1" : "0"
        } else {
            value = nil
        }
    }

    /// Never traps: oversized, fractional or non-finite values become nil.
    var intValue: Int? {
        guard let value else { return nil }
        if let int = Int(value) { return int }
        return Double(value).flatMap { Int(exactly: $0) }
    }
}
