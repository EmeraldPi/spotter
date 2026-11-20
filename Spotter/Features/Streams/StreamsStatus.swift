import SpotterModels

enum StreamsStatus: Equatable {
    case noSources, pending, noStreams, ready

    /// Priority: no sources, then streams to show (even while a rematch runs), then pending, then none found.
    static func resolve(hasSources: Bool, isPending: Bool, matches: GameMatches?) -> StreamsStatus {
        if !hasSources { return .noSources }
        if (matches?.streamCount ?? 0) > 0 { return .ready }
        return isPending ? .pending : .noStreams
    }
}
