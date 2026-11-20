/// A deterministic Multiview scene for DEBUG demos and screenshots. Pure values: never a URL or credential.
enum MultiviewDemoScenario: String, CaseIterable, Equatable {
    case two
    case four
    case focus
    case connectionLimit = "connection-limit"

    var tileCount: Int { self == .two ? 2 : 4 }
}
