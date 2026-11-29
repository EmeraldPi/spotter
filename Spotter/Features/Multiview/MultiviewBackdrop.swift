import Playback
import SwiftUI

/// Full-screen backdrop behind Multiview: black whenever tiles exist (so landscape safe-area bands never show the
/// light theme around the video), the theme background for the empty state.
struct MultiviewBackdrop: View {
    let hasTiles: Bool

    var body: some View {
        switch MultiviewChromePolicy.backdrop(hasTiles: hasTiles) {
        case .black: Color.black.ignoresSafeArea()
        case .theme: Color.clear
        }
    }
}
