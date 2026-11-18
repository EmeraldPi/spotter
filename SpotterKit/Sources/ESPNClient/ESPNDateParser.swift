import Foundation

enum ESPNDateParser {
    /// Parses ISO 8601 with or without seconds and fractional seconds (`2026-11-18T01:00Z` and `…T01:00:00Z`).
    static func parse(_ string: String?) -> Date? {
        guard var text = string?.trimmingCharacters(in: .whitespaces), !text.isEmpty else { return nil }
        if let range = text.range(of: #"T\d{2}:\d{2}(?=Z|[+-]\d{2}:?\d{2}$|$)"#, options: .regularExpression) {
            text.insert(contentsOf: ":00", at: range.upperBound)
        }
        let plain = ISO8601DateFormatter()
        plain.formatOptions = [.withInternetDateTime]
        if let date = plain.date(from: text) { return date }
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return fractional.date(from: text)
    }
}
