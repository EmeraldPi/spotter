public enum QueryDates: Sendable, Hashable {
    /// One call covering local yesterday through the day after tomorrow.
    case range
    /// One call per local day: today and tomorrow.
    case perDay
}
