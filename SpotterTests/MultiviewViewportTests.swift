import CoreGraphics
import Testing
@testable import Spotter

@Suite struct MultiviewViewportTests {
    @Test func unmeasuredOrZeroSizeIsConservativeTwo() {
        #expect(MultiviewViewport.visibleLimit(size: .zero) == 2)
        #expect(MultiviewViewport.visibleLimit(size: CGSize(width: 0, height: 800)) == 2)
        #expect(MultiviewViewport.visibleLimit(size: CGSize(width: 800, height: -1)) == 2)
    }

    @Test func everyMeasuredSizeIsFourIncludingPhonePortrait() {
        #expect(MultiviewViewport.visibleLimit(size: CGSize(width: 390, height: 844)) == 4)
        #expect(MultiviewViewport.visibleLimit(size: CGSize(width: 844, height: 390)) == 4)
        #expect(MultiviewViewport.visibleLimit(size: CGSize(width: 834, height: 1194)) == 4)
    }
}
