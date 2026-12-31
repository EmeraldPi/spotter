/// How visible tiles are arranged. Layout changes never touch engines.
public enum MultiviewLayout: String, CaseIterable, Sendable {
    case grid
    /// One big (pinned) tile with the others small, in a row over its lower part.
    case focus
    /// The pinned tile with the others stacked beside it (Apple TV only).
    case side

    /// What a layout button that cycles switches to.
    public var next: MultiviewLayout {
        switch self {
        case .grid: .focus
        case .focus: .side
        case .side: .grid
        }
    }
}
