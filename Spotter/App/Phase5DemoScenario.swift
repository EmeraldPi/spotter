/// A deterministic Phase 5 scene for DEBUG demos and screenshots. Pure values: never a URL, credential or path.
enum Phase5DemoScenario: String, CaseIterable, Sendable {
    case search
    case prefill
    case searchEmpty = "search-empty"
    case searchLarge = "search-large"
    case settings
    case favorites
    case hidden
    case order
    case appearanceLight = "appearance-light"
    case appearanceDark = "appearance-dark"
    case about
    case license
}
