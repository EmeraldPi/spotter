import CoreGraphics
import Testing
@testable import Spotter

@Suite struct MultiviewViewportTests {
    @Test func unmeasuredOrZeroSizeIsConservativeTwoOnEveryDevice() {
        for isPhone in [true, false] {
            #expect(MultiviewViewport.visibleLimit(isPhone: isPhone, size: .zero) == 2)
            #expect(MultiviewViewport.visibleLimit(isPhone: isPhone, size: CGSize(width: 0, height: 800)) == 2)
            #expect(MultiviewViewport.visibleLimit(isPhone: isPhone, size: CGSize(width: 800, height: -1)) == 2)
        }
    }

    @Test func phoneOrientationDecidesTwoOrFour() {
        #expect(MultiviewViewport.visibleLimit(isPhone: true, size: CGSize(width: 390, height: 844)) == 2)
        #expect(MultiviewViewport.visibleLimit(isPhone: true, size: CGSize(width: 500, height: 500)) == 2)
        #expect(MultiviewViewport.visibleLimit(isPhone: true, size: CGSize(width: 844, height: 390)) == 4)
    }

    @Test func iPadIsFourOnceMeasured() {
        #expect(MultiviewViewport.visibleLimit(isPhone: false, size: CGSize(width: 834, height: 1194)) == 4)
        #expect(MultiviewViewport.visibleLimit(isPhone: false, size: CGSize(width: 1194, height: 834)) == 4)
    }
}
