import Foundation
import SpotterModels
import SpotterSearch
import Testing
@testable import Spotter

@MainActor
struct SearchResultsListTests {
    private static let a = SourceID(rawValue: UUID(uuidString: "00000000-0000-0000-0000-00000000000A")!)
    private static let b = SourceID(rawValue: UUID(uuidString: "00000000-0000-0000-0000-00000000000B")!)

    private static func result(_ index: Int) -> ChannelSearchResult {
        let source = index.isMultiple(of: 2) ? a : b
        let name = "Channel \(index)"
        let channel = Channel(
            id: ChannelID(sourceID: source, key: name), sourceID: source, name: name, normalizedName: name,
            streamURL: URL(string: "http://example.invalid/\(index)")!)
        return ChannelSearchResult(channel: channel, sourceName: "Source")
    }

    @Test func restrictingNeverGrowsAndKeepsFlags() {
        let results = SearchResults(
            channels: (0..<50).map(Self.result), hasMoreTeams: true, hasMoreGames: true, hasMoreChannels: true)
        #expect(SearchResultsList.restricting(results, to: [Self.a, Self.b]) == results)

        let restricted = SearchResultsList.restricting(results, to: [Self.a])
        #expect(restricted.channels.count <= 50)
        #expect(restricted.channels.count == 25)
        #expect(restricted.channels.allSatisfy { $0.channel.sourceID == Self.a })
        #expect(restricted.hasMoreTeams && restricted.hasMoreGames && restricted.hasMoreChannels)
    }
}
