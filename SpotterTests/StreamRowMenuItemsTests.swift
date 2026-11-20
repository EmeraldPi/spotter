import Foundation
import Matching
import SpotterModels
import Testing
@testable import Spotter

struct StreamRowMenuItemsTests {
    private let source = SourceID.new()
    private let espn = NetworkRef(key: "espn", displayName: "ESPN")
    private let abc = NetworkRef(key: "abc", displayName: "ABC")

    private func match(_ key: String, kind: MatchKind, network: NetworkRef? = nil) -> StreamMatch {
        let channel = Channel(
            id: ChannelID(sourceID: source, key: key), sourceID: source, name: key, normalizedName: key,
            streamURL: URL(string: "http://example.com/\(key)")!)
        return StreamMatch(
            channel: channel, sourceName: "S", sourceOrder: 0, kind: kind, score: 100, network: network, programme: nil)
    }

    @Test func broadcastRowOffersOnlyItsOwnNetwork() {
        let row = match("a", kind: .broadcast, network: espn)
        let items = StreamRowMenuItems.items(for: row, network: espn, networks: [espn, abc], overrides: MatchOverrides())
        #expect(items.map(\.network) == [espn])
        #expect(items.map(\.isPinned) == [false])
    }

    @Test func guideRowListsEveryGameNetworkAndReadsPinStateFromOverrides() {
        let row = match("g", kind: .guide)
        var overrides = MatchOverrides()
        overrides.pin(row.channel.id, sourceID: source, networkKey: "espn")
        let items = StreamRowMenuItems.items(for: row, network: nil, networks: [espn, abc], overrides: overrides)
        #expect(items.map(\.network) == [espn, abc])
        #expect(items.map(\.isPinned) == [true, false])
    }

    @Test func pinStateIgnoresMatchIsPinnedFlag() {
        var row = match("g", kind: .name)
        row.isPinned = true
        let items = StreamRowMenuItems.items(for: row, network: nil, networks: [espn], overrides: MatchOverrides())
        #expect(items.map(\.isPinned) == [false])
    }

    @Test func pinToAnotherChannelIsNotPinned() {
        let row = match("g", kind: .guide)
        var overrides = MatchOverrides()
        overrides.pin(ChannelID(sourceID: source, key: "other"), sourceID: source, networkKey: "espn")
        let items = StreamRowMenuItems.items(for: row, network: nil, networks: [espn], overrides: overrides)
        #expect(items.map(\.isPinned) == [false])
    }

    @Test func gameListingEspnTwiceYieldsOneItem() {
        func broadcast(_ name: String, priority: Int) -> Broadcast {
            Broadcast(name: name, shortName: name, callLetters: nil, slug: nil, medium: .tv, isNational: true, priority: priority)
        }
        let game = PreviewData.liveGame
        let doubled = Game(
            id: game.id, league: game.league, startDate: game.startDate, name: game.name, shortName: game.shortName,
            status: game.status, away: game.away, home: game.home,
            broadcasts: [broadcast("ESPN", priority: 1), broadcast("ESPN", priority: 2)])
        let networks = NetworkResolver().networks(for: doubled)
        let items = StreamRowMenuItems.items(
            for: match("g", kind: .guide), network: nil, networks: networks, overrides: MatchOverrides())
        #expect(items.count == 1)
        #expect(items.first?.network.key == "espn")
    }
}
