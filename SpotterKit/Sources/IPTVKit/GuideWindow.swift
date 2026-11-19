import Foundation

public struct GuideWindow: Sendable, Equatable {
    public let start: Date
    public let end: Date

    public init(start: Date, end: Date) {
        self.start = start
        self.end = end
    }

    /// `[now − 6 h, start of the day after tomorrow)` in `calendar`.
    public static func around(now: Date, calendar: Calendar) -> GuideWindow {
        let startOfToday = calendar.startOfDay(for: now)
        let end = calendar.date(byAdding: .day, value: 2, to: startOfToday) ?? now.addingTimeInterval(48 * 3600)
        return GuideWindow(start: now.addingTimeInterval(-6 * 3600), end: end)
    }

    /// True when `[start, stop)` overlaps `[self.start, self.end)`.
    public func contains(start: Date, stop: Date) -> Bool {
        start < end && stop > self.start
    }
}
