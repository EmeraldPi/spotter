/// How visible tiles are arranged. Layout changes never touch engines.
public enum MultiviewLayout: String, CaseIterable, Sendable {
    case grid
    case focus
}
