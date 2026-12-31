import SwiftUI

/// Full-screen backdrop behind Multiview: dark gray whenever tiles exist, whatever the root appearance; the empty state
/// keeps the theme background.
struct MultiviewBackdrop: View {
    static let gray = Color(white: 0.11)
    let hasTiles: Bool

    var body: some View {
        if hasTiles { Self.gray.ignoresSafeArea() }
    }
}
