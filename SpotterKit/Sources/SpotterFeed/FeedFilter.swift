import SpotterModels

public struct FeedFilter: Equatable, Sendable {
    public var liveOnly = false
    public var sport: Sport? = nil

    public init(liveOnly: Bool = false, sport: Sport? = nil) {
        self.liveOnly = liveOnly
        self.sport = sport
    }
}
