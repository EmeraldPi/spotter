import SwiftUI

/// An explicitly drawn glass capsule behind a toolbar control. The glass lives inside the control's own view hierarchy, so
/// an `.opacity` applied outside this modifier fades background and content on one clock (a system toolbar pill would not).
struct MultiviewGlassCapsule: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .glassEffect(.regular, in: .capsule)
    }
}

extension View {
    func multiviewGlassCapsule() -> some View { modifier(MultiviewGlassCapsule()) }
}
