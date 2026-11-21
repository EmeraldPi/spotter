import Foundation
import SpotterModels
import SpotterSearch
import Testing
@testable import Spotter

@MainActor
@Suite struct SearchPresentationTests {
    private struct Boom: Error {}

    private static func channelResult() -> ChannelSearchResult {
        let source = SourceID(rawValue: UUID())
        let channel = Channel(
            id: ChannelID(sourceID: source, key: "c"), sourceID: source, name: "c", normalizedName: "c",
            streamURL: URL(string: "http://example.invalid/c")!)
        return ChannelSearchResult(channel: channel, sourceName: "S")
    }

    @Test func channelErrorWithNoTeamsOrGamesShowsTheProblemNotNoMatch() async {
        let store = SearchStore(
            sleep: { _ in },
            searchSchedule: { _, _, _, _ in .empty },
            searchChannels: { _, _ in throw Boom() })
        let source = SourceID(rawValue: UUID())
        await store.update(
            query: "lakers", games: [], gamesRevision: 1, contentRevision: 1, enabledSourceIDs: [source],
            loadContent: { [] })
        #expect(store.problem == SearchStore.channelProblem)
        let state = SearchPresentation.resolve(
            isBlank: false, results: store.results, isSearching: store.isSearching, problem: store.problem)
        #expect(state == .problem("Couldn't search your channels."))
        #expect(state != .noResults)
    }

    @Test func noProblemKeepsTheOrdinaryStates() {
        let empty = SearchResults.empty
        #expect(SearchPresentation.resolve(isBlank: true, results: empty, isSearching: false, problem: nil) == .prompt)
        #expect(SearchPresentation.resolve(isBlank: false, results: empty, isSearching: true, problem: nil) == .searching)
        #expect(SearchPresentation.resolve(isBlank: false, results: empty, isSearching: false, problem: nil) == .noResults)
        let hit = SearchResults(channels: [Self.channelResult()])
        #expect(SearchPresentation.resolve(isBlank: false, results: hit, isSearching: false, problem: nil) == .results)
    }

    @Test func hitsStillShowResultsAlongsideAProblem() {
        let hit = SearchResults(channels: [Self.channelResult()])
        #expect(
            SearchPresentation.resolve(isBlank: false, results: hit, isSearching: false, problem: "x") == .results)
    }
}
