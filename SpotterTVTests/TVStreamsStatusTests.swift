import SwiftUI
import Testing
@testable import SpotterTV

@MainActor @Suite struct TVStreamsStatusTests {
    /// The game page stacks its sections from the left, so a message that hugs its text sits off center.
    @Test func noStreamsMessageSpansThePage() {
        let view = UIHostingController(rootView: TVStreamsStatusView(status: .noStreams, game: PreviewData.liveGame))
        #expect(view.sizeThatFits(in: CGSize(width: 1760, height: 900)).width == 1760)
    }
}
