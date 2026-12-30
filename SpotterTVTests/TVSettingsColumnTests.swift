import SwiftUI
import Testing
@testable import SpotterTV

@MainActor @Suite struct TVSettingsColumnTests {
    /// Empty Settings screens overlay their message on the column, so a collapsed column squeezes the text.
    @Test func columnKeepsItsFullWidthWithoutRows() {
        let size = CGSize(width: 800, height: 600)
        let empty = UIHostingController(rootView: TVSettingsColumn { EmptyView() })
        let filled = UIHostingController(rootView: TVSettingsColumn { Color.clear.frame(height: 60) })
        #expect(filled.sizeThatFits(in: size).width == 800)
        #expect(empty.sizeThatFits(in: size).width == 800)
    }
}
