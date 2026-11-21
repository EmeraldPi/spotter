import SwiftUI

/// A persistent, subtle dark gradient along the very top of the full-bleed canvas so the status-bar glyphs and the
/// chrome title stay readable over bright video. It never fades with chrome, never takes touches, and is an overlay
/// only (no layout or measurement effect).
struct MultiviewTopScrim: View {
    static let height: CGFloat = 72
    static let topOpacity = 0.35
    static let stops: [Gradient.Stop] = [
        .init(color: .black.opacity(topOpacity), location: 0),
        .init(color: .black.opacity(0), location: 1),
    ]

    var body: some View {
        LinearGradient(stops: Self.stops, startPoint: .top, endPoint: .bottom)
            .frame(height: Self.height)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
