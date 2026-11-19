import SpotterModels

public struct XMLTVGuide: Sendable {
    public let channels: [GuideChannel]
    public let programmes: [Programme]

    public init(channels: [GuideChannel], programmes: [Programme]) {
        self.channels = channels
        self.programmes = programmes
    }
}
