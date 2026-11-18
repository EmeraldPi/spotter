public enum ScheduleDay: String, CaseIterable, Sendable {
    case today, tomorrow

    public var title: String {
        switch self {
        case .today: "Today"
        case .tomorrow: "Tomorrow"
        }
    }
}
