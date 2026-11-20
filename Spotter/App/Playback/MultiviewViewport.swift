import CoreGraphics

/// How many Multiview tiles fit, from the root container's measured size. Pure: the idiom is passed in.
enum MultiviewViewport {
    /// Phone portrait (height ≥ width) → 2; phone landscape → 4; iPad → 4. An unmeasured or zero size is
    /// conservative: 2 on every device.
    static func visibleLimit(isPhone: Bool, size: CGSize) -> Int {
        guard size.width.isFinite, size.height.isFinite, size.width > 0, size.height > 0 else { return 2 }
        guard isPhone else { return 4 }
        return size.height >= size.width ? 2 : 4
    }
}
