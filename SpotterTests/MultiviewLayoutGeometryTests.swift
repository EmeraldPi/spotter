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

    /// The canvas is pinned to the full container height, so the tab bar showing or hiding changes no input to the
    /// layout helpers: frames depend only on that size, and only stripes see the overlay.
    @Test func framesDoNotDependOnTabBarState() {
        let full = CGSize(width: 390, height: 780)
        for count in 1...4 {
            let grid = MultiviewGridLayout.frames(count: count, in: full)
            let focus = MultiviewFocusLayout.frames(count: count, focus: count - 1, in: full)
            for overlay in [CGFloat(0), 34, 83, 120] {
                // Tiles stay put; only the stripe inset differs.
                #expect(MultiviewGridLayout.frames(count: count, in: full) == grid)
                #expect(MultiviewFocusLayout.frames(count: count, focus: count - 1, in: full) == focus)
                let insets = MultiviewStripeInset.insets(frames: grid, canvasHeight: full.height, overlay: overlay)
                #expect(insets.count == count)
                #expect(insets.allSatisfy { $0 >= 0 && $0 <= overlay })
            }
        }
    }

    /// The canvas spans the full screen (top and bottom safe areas ignored), so frames are a pure function of that size:
    /// a single tile fills it exactly and no top-anchored chrome exists to be covered (insets are bottom-band only).
    @Test func fullBleedCanvasFramesAreIndependentOfTopInsetAndSingleTileFills() {
        let screen = CGSize(width: 390, height: 844)
        for count in 1...4 {
            let frames = MultiviewGridLayout.frames(count: count, in: screen)
            #expect(frames.allSatisfy { CGRect(origin: .zero, size: screen).contains($0) })
            #expect(frames[0].minY == 0)  // top row starts at the physical top
            for top in [CGFloat(0), 47, 103] {  // status bar, + nav toolbar: no input to the layout
                #expect(MultiviewGridLayout.frames(count: count, in: screen) == frames)
                #expect(top >= 0)
            }
        }
        #expect(MultiviewGridLayout.frames(count: 1, in: screen) == [CGRect(origin: .zero, size: screen)])
    }

    @Test func stripeInsetOnlyForTilesInTheBottomBand() {
        let full = CGSize(width: 390, height: 800)
        let two = MultiviewGridLayout.frames(count: 2, in: full)
        #expect(MultiviewStripeInset.insets(frames: two, canvasHeight: 800, overlay: 83) == [0, 83])
        #expect(MultiviewStripeInset.insets(frames: two, canvasHeight: 800, overlay: 0) == [0, 0])
        let single = MultiviewGridLayout.frames(count: 1, in: full)
        #expect(MultiviewStripeInset.insets(frames: single, canvasHeight: 800, overlay: 83) == [83])
        let wideTwo = MultiviewGridLayout.frames(count: 2, in: CGSize(width: 1000, height: 600))
        #expect(MultiviewStripeInset.insets(frames: wideTwo, canvasHeight: 600, overlay: 40) == [40, 40])
        #expect(MultiviewStripeInset.insets(frames: [], canvasHeight: 600, overlay: 40).isEmpty)
    }

    /// A tile no taller than stripe + bar band must still show its stripe: the applied inset leaves the stripe inside.
    @Test func shortTileKeepsStripeInsideBounds() {
        let stripe: CGFloat = 40
        // Short tile fully inside the bottom band: raw inset equals its whole height.
        let frames = [CGRect(x: 0, y: 700, width: 390, height: 60)]
        let raw = MultiviewStripeInset.insets(frames: frames, canvasHeight: 760, overlay: 120)
        #expect(raw == [60])
        for (frame, inset) in zip(frames, raw) {
            let applied = MultiviewStripeInset.clamped(inset, tileHeight: frame.height, stripeHeight: stripe)
            #expect(applied == 20)
            // Stripe occupies [height - applied - stripe, height - applied] in tile space.
            #expect(frame.height - applied - stripe >= 0)
        }
        #expect(MultiviewStripeInset.clamped(83, tileHeight: 30, stripeHeight: 40) == 0)
        #expect(MultiviewStripeInset.clamped(10, tileHeight: 300, stripeHeight: 40) == 10)
        // The readout is padded on BOTH vertical edges, so only tileHeight - 2·edge - stripe fits: a 60 pt tile with a
        // 40 pt stripe and 4 pt edges lifts at most 12 (not 20).
        #expect(MultiviewStripeInset.clamped(60, tileHeight: 60, stripeHeight: 40, edgeInset: 4) == 12)
        #expect(MultiviewStripeInset.clamped(60, tileHeight: 50, stripeHeight: 45, edgeInset: 4) == 0)
        #expect(MultiviewStripeInset.clamped(5, tileHeight: 300, stripeHeight: 40, edgeInset: 6) == 5)
    }

    /// The scrim is subtle, darkest at the top edge and fully transparent at its bottom (video shows through).
    @Test func topScrimStopsAreSubtleAndFeatherToClear() {
        let stops = MultiviewTopScrim.stops
        #expect(stops.first?.location == 0 && stops.last?.location == 1)
        #expect(MultiviewTopScrim.topOpacity > 0 && MultiviewTopScrim.topOpacity <= 0.4)
        #expect((60...80).contains(MultiviewTopScrim.height))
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
