public enum Sport: String, CaseIterable, Codable, Sendable, Hashable {
    case football, basketball, hockey, baseball, soccer, tennis, mma

    public var displayName: String {
        switch self {
        case .football: "Football"
        case .basketball: "Basketball"
        case .hockey: "Hockey"
        case .baseball: "Baseball"
        case .soccer: "Soccer"
        case .tennis: "Tennis"
        case .mma: "MMA"
        }
    }

    public var symbolName: String {
        switch self {
        case .football: "football.fill"
        case .basketball: "basketball.fill"
        case .hockey: "hockey.puck.fill"
        case .baseball: "baseball.fill"
        case .soccer: "soccerball"
        case .tennis: "tennisball.fill"
        case .mma: "figure.boxing"
        }
    }
}
