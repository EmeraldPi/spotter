import Foundation

enum ESPNDateParser {
    /// Parses ISO 8601 with or without seconds and fractional seconds (`2026-11-18T01:00Z` and `…T01:00:00Z`).
    static func parse(_ string: String?) -> Date? {
        guard var text = string?.trimmingCharacters(in: .whitespaces), !text.isEmpty else { return nil }
        if let range = text.range(of: #"T\d{2}:\d{2}(?=Z|[+-]\d{2}:?\d{2}$|$)"#, options: .regularExpression) {
            text.insert(contentsOf: ":00", at: range.upperBound)
        }
        if let date = try? Date(text, strategy: .iso8601) { return date }
        let fractional = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
        return try? Date(text, strategy: fractional)
    }
}
