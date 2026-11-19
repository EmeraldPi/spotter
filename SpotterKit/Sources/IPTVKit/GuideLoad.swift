public struct GuideLoad: Sendable {
    public let guide: XMLTVGuide

    public init(guide: XMLTVGuide) {
        self.guide = guide
    }
}
