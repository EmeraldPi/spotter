import SpotterFeed

/// What the Games screen shows when the feed has no rows.
enum GamesEmptyPresentation: Equatable {
    case loading, unavailable(String), filtered, empty

    static func resolve(hasFetched: Bool, isRefreshing: Bool, problem: String?, filter: FeedFilter) -> Self {
        if !hasFetched && isRefreshing { return .loading }
        if !hasFetched, let problem { return .unavailable(problem) }
        if !hasFetched { return .loading }
        if filter.liveOnly || filter.sport != nil { return .filtered }
        return .empty
    }

    /// True for `.loading` and `.unavailable`: until a fetch has succeeded the empty state owns the status,
    /// so the inline `refreshProblem` footnote is hidden (including while Retry is in flight).
    var hidesInlineProblemFootnote: Bool {
        switch self {
        case .loading, .unavailable: true
        case .filtered, .empty: false
        }
    }
}
