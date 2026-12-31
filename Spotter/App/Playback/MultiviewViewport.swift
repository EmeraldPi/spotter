import CoreGraphics

/// How many Multiview tiles fit, from the root container's measured size.
enum MultiviewViewport {
    /// Four on every device and in every orientation; an unmeasured or zero size is conservative: 2.
    static func visibleLimit(size: CGSize) -> Int {
        guard size.width.isFinite, size.height.isFinite, size.width > 0, size.height > 0 else { return 2 }
        return 4
    }

    #if os(tvOS)
    /// tvOS always takes the large-screen path: four tiles at any size; no portrait rule, no rotation, no idiom.
    static var televisionLimit: Int { 4 }
    #endif
}
