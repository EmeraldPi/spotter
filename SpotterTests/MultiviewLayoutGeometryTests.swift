import CoreGraphics
import Testing
@testable import Spotter

@Suite struct MultiviewLayoutGeometryTests {
    private let portrait = CGSize(width: 390, height: 700)
    private let wide = CGSize(width: 1000, height: 600)

    private func isWide(_ frame: CGRect) -> Bool { abs(frame.width / frame.height - 16.0 / 9) < 0.001 }

    private func fits(_ frames: [CGRect], _ size: CGSize) -> Bool {
        frames.allSatisfy { CGRect(origin: .zero, size: size).insetBy(dx: -0.01, dy: -0.01).contains($0) }
    }

    @Test func everyTileStaysSixteenByNineInsideBounds() {
        for size in [portrait, wide, CGSize(width: 844, height: 300)] {
            for count in 1...4 {
                let grid = MultiviewGridLayout.frames(count: count, in: size)
                let featured = MultiviewFeaturedLayout.frames(count: count, pinned: count - 1, in: size)
                #expect(grid.count == count && grid.allSatisfy(isWide) && fits(grid, size))
                #expect(featured.count == count && featured.allSatisfy(isWide) && fits(featured, size))
            }
        }
        #expect(MultiviewGridLayout.frames(count: 0, in: wide).isEmpty)
    }

    @Test func portraitStacksEqualTilesInOneColumn() {
        for count in 2...4 {
            let frames = MultiviewGridLayout.frames(count: count, in: portrait)
            #expect(Set(frames.map(\.width)).count == 1)
            #expect(frames.allSatisfy { abs($0.midX - portrait.width / 2) < 0.01 })
            #expect(zip(frames, frames.dropFirst()).allSatisfy { $1.minY > $0.maxY })
        }
    }

    @Test func landscapeFourIsTwoByTwo() {
        let four = MultiviewGridLayout.frames(count: 4, in: wide)
        #expect(four[0].minY == four[1].minY && four[2].minY == four[3].minY)
        #expect(four[0].minX == four[2].minX && four[1].minX > four[0].maxX && four[2].minY > four[0].maxY)
    }

    @Test func landscapeThirdTileIsCenteredOnTheSecondRow() {
        let three = MultiviewGridLayout.frames(count: 3, in: wide)
        #expect(three[0].minY == three[1].minY && three[2].minY > three[0].maxY)
        #expect(abs(three[2].midX - wide.width / 2) < 0.01)
        #expect(three[2].size == three[0].size)
    }

    /// The bars shrink the space until it can be nearly square; the caller's orientation still decides the columns.
    @Test func callerOrientationOverridesTheSpaceLeftByTheBars() {
        let square = CGSize(width: 500, height: 510)
        let two = MultiviewGridLayout.frames(count: 2, in: square, stacks: false)
        #expect(two[0].minY == two[1].minY)
    }

    @Test func featuredPutsTheOthersInARowOverThePinnedTile() {
        let frames = MultiviewFeaturedLayout.frames(count: 4, pinned: 2, in: wide)
        let big = frames[2]
        let small = [frames[0], frames[1], frames[3]]
        #expect(small.allSatisfy { big.contains($0) && $0.width < big.width && $0.minY > big.midY })
        #expect(Set(small.map(\.minY)).count == 1 && zip(small, small.dropFirst()).allSatisfy { $1.minX > $0.maxX })
        #expect(abs((small[0].minX + small[2].maxX) / 2 - big.midX) < 0.01)
    }
}
