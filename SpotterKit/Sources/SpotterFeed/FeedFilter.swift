import SpotterModels

public struct FeedFilter: Equatable, Sendable {
    public var liveOnly = false
    public var sport: Sport? = nil
    public var favoritesOnly = false

    public init(liveOnly: Bool = false, sport: Sport? = nil, favoritesOnly: Bool = false) {
        self.liveOnly = liveOnly
        self.sport = sport
        self.favoritesOnly = favoritesOnly
    }
}
