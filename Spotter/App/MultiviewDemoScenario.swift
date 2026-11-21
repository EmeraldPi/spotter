/// A deterministic Multiview scene for DEBUG demos and screenshots. Pure values: never a URL or credential.
enum MultiviewDemoScenario: String, CaseIterable, Equatable {
    case one
    case two
    case four
    case focus
    case connectionLimit = "connection-limit"
    /// Four tiles plus an incoming stream: the full-session replacement chooser is open.
    case replacement
    /// Two tiles with the swap picker open on the first.
    case swap

    var tileCount: Int { self == .one ? 1 : self == .two || self == .swap ? 2 : 4 }
}
