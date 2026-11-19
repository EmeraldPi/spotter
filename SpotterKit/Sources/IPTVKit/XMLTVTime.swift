import Foundation

public enum XMLTVTime {
    private static let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }()

    /// Parses `yyyyMMddHHmmss[ ±HHMM]`. Seconds may be omitted (`yyyyMMddHHmm`); a missing offset means UTC.
    public static func parse(_ text: String) -> Date? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        let parts = trimmed.split(separator: " ", omittingEmptySubsequences: true)
        guard parts.count == 1 || parts.count == 2, let stamp = parts.first else { return nil }
        let digits = Array(stamp.utf8)
        guard digits.count == 12 || digits.count == 14, digits.allSatisfy({ $0 >= 48 && $0 <= 57 }) else { return nil }
        func number(_ range: Range<Int>) -> Int { digits[range].reduce(0) { $0 * 10 + Int($1 - 48) } }

        var offsetSeconds = 0
        if parts.count == 2 {
            let zone = Array(parts[1].utf8)
            guard zone.count == 5, zone[0] == 43 || zone[0] == 45,
                  zone[1...].allSatisfy({ $0 >= 48 && $0 <= 57 }) else { return nil }
            let hours = Int(zone[1] - 48) * 10 + Int(zone[2] - 48)
            let minutes = Int(zone[3] - 48) * 10 + Int(zone[4] - 48)
            guard hours <= 23, minutes <= 59 else { return nil }
            offsetSeconds = (hours * 3600 + minutes * 60) * (zone[0] == 45 ? -1 : 1)
        }

        let parts6 = DateComponents(
            year: number(0..<4), month: number(4..<6), day: number(6..<8),
            hour: number(8..<10), minute: number(10..<12), second: digits.count == 14 ? number(12..<14) : 0
        )
        guard (1...12).contains(parts6.month!), (1...31).contains(parts6.day!),
              parts6.hour! <= 23, parts6.minute! <= 59, parts6.second! <= 59,
              let local = utc.date(from: parts6),
              utc.dateComponents([.month, .day], from: local) == DateComponents(month: parts6.month, day: parts6.day)
        else { return nil }
        return local.addingTimeInterval(-TimeInterval(offsetSeconds))
    }
}
