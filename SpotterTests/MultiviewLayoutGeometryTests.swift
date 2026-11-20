import CoreGraphics
import Testing
@testable import Spotter

@Suite struct MultiviewLayoutGeometryTests {
    private let portrait = CGSize(width: 390, height: 700)
    private let wide = CGSize(width: 1000, height: 600)

    @Test func gridOneFillsAndTwoStackInPortrait() {
        #expect(MultiviewGridLayout.frames(count: 1, in: portrait) == [CGRect(origin: .zero, size: portrait)])
        let two = MultiviewGridLayout.frames(count: 2, in: portrait)
        #expect(two.count == 2)
        #expect(two[0].width == portrait.width && two[0].height == two[1].height)
        #expect(two[1].minY > two[0].maxY - 0.001)
    }

    @Test func gridTwoSitSideBySideWhenWide() {
        let two = MultiviewGridLayout.frames(count: 2, in: wide)
        #expect(two[0].height == wide.height && two[1].minX > two[0].maxX - 0.001)
    }

    @Test func gridFourIsTwoByTwoInsideBounds() {
        let four = MultiviewGridLayout.frames(count: 4, in: wide)
        #expect(four.count == 4)
        #expect(four.allSatisfy { CGRect(origin: .zero, size: wide).contains($0) })
        #expect(four[0].width == four[3].width && four[0].height == four[3].height)
    }

    @Test func gridThreeLastTileSpansRow() {
        let three = MultiviewGridLayout.frames(count: 3, in: wide)
        #expect(three[2].width == wide.width)
    }

    @Test func focusStacksInPortraitAndCompactWindows() {
        #expect(MultiviewFocusLayout.usesStackedArrangement(portrait))
        #expect(MultiviewFocusLayout.usesStackedArrangement(CGSize(width: 500, height: 400)))
        #expect(!MultiviewFocusLayout.usesStackedArrangement(wide))
    }

    @Test func focusLargeAboveWhenStackedAndLeftWhenWide() {
        let stacked = MultiviewFocusLayout.frames(count: 3, focus: 1, in: portrait)
        #expect(stacked[1].height > stacked[0].height && stacked[1].minY == 0)
        let side = MultiviewFocusLayout.frames(count: 3, focus: 0, in: wide)
        #expect(side[0].minX == 0 && side[0].width > side[1].width && side[1].minX > side[0].maxX - 0.001)
    }

    @Test func focusFramesStayInsideBounds() {
        for size in [portrait, wide] {
            for count in 1...4 {
                let frames = MultiviewFocusLayout.frames(count: count, focus: count - 1, in: size)
                #expect(frames.count == count)
                #expect(frames.allSatisfy { CGRect(origin: .zero, size: size).insetBy(dx: -0.01, dy: -0.01).contains($0) })
            }
        }
    }
}
