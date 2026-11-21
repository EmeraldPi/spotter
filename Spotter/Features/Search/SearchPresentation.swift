import SpotterSearch

/// Which full-page state Search shows. Pure so the precedence is testable: a channel-search error is never
/// disguised as a genuine "no results".
enum SearchPresentation: Equatable {
    case prompt
    case problem(String)
    case searching
    case noResults
    case results

    static func resolve(isBlank: Bool, results: SearchResults, isSearching: Bool, problem: String?) -> Self {
        if isBlank { return .prompt }
        if !results.teams.isEmpty || !results.games.isEmpty || !results.channels.isEmpty { return .results }
        if let problem { return .problem(problem) }
        return isSearching ? .searching : .noResults
    }
}
