import SpotterModels

enum StreamsStatus: Equatable {
    case noSources, noEnabledSources, pending, noStreams, ready

    /// Priority: no sources, none enabled, then streams to show (even while a rematch runs), then pending, then none found.
    static func resolve(hasSources: Bool, hasEnabledSources: Bool, isPending: Bool, matches: GameMatches?) -> StreamsStatus {
        if !hasSources { return .noSources }
        if !hasEnabledSources { return .noEnabledSources }
        if (matches?.streamCount ?? 0) > 0 { return .ready }
        return isPending ? .pending : .noStreams
    }
}
