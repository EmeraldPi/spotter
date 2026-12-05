import Foundation

/// Canonical encoding shared by every synced document: sorted keys, ISO 8601 dates with milliseconds.
public enum SyncCoding {
    private static let dateFormat = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
    private static let plainDateFormat = Date.ISO8601FormatStyle()

    public static func encode<T: Encodable>(_ value: T) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(isoMillis(date))
        }
        return try encoder.encode(value)
    }

    /// Whole seconds are formatted by Foundation and the milliseconds appended from integer math, because
    /// formatting a fractional double truncates (1.123 is stored as 1.12299…).
    private static func isoMillis(_ date: Date) -> String {
        let totalMillis = Int64((date.timeIntervalSince1970 * 1000).rounded())
        let seconds = totalMillis >= 0 ? totalMillis / 1000 : (totalMillis - 999) / 1000
        let millis = totalMillis - seconds * 1000
        let base = Date(timeIntervalSince1970: TimeInterval(seconds)).formatted(plainDateFormat)
        let fraction = String(format: "%03d", Int(millis))
        return base.hasSuffix("Z") ? base.dropLast() + "." + fraction + "Z" : base
    }

    public static func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let string = try decoder.singleValueContainer().decode(String.self)
            // Canonicalize to whole milliseconds so identical encodings always decode to identical Dates.
            func canonical(_ date: Date) -> Date {
                Date(timeIntervalSince1970: (date.timeIntervalSince1970 * 1000).rounded() / 1000)
            }
            if let date = try? dateFormat.parse(string) { return canonical(date) }
            if let date = try? plainDateFormat.parse(string) { return canonical(date) }
            throw DecodingError.dataCorrupted(
                .init(codingPath: decoder.codingPath, debugDescription: "Bad date"))
        }
        return try decoder.decode(type, from: data)
    }
}
