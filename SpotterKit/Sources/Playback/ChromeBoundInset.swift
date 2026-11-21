import CoreGraphics

/// An inset (e.g. the tab bar height) that follows a live measurement only while the chrome is visible.
/// While the chrome is hidden or fading, the last visible-state value is kept, so layout that depends on it never
/// moves on a chrome transition (only opacity changes).
public struct ChromeBoundInset: Equatable, Sendable {
    public private(set) var value: CGFloat

    public init(value: CGFloat = 0) {
        self.value = value
    }

    /// Records `live` only when `chromeVisible`; otherwise ignores it.
    public mutating func sample(live: CGFloat, chromeVisible: Bool) {
        guard chromeVisible, live != value else { return }
        value = live
    }
}
