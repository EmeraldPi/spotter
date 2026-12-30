import Foundation
import Testing
@testable import SpotterModels

@Suite struct StreamShortlistTests {
    let source = SourceID.new()

    func match(_ name: String, kind: MatchKind = .broadcast, alsoIn: [MatchKind] = [], pinned: Bool = false) -> StreamMatch {
        let channel = Channel(
            id: ChannelID(sourceID: source, key: name), sourceID: source, name: name, normalizedName: name,
            streamURL: URL(string: "http://example.invalid/\(name)")!)
        return StreamMatch(
            channel: channel, sourceName: "S", sourceOrder: 0, kind: kind, score: 80, network: nil, programme: nil,
            alsoIn: alsoIn, isPinned: pinned)
    }

    func stations(_ count: Int) -> [StreamMatch] { (0..<count).map { match("s\($0)") } }

    @Test func shortListsAreShownWhole() {
        let list = [match("yes", alsoIn: [.guide])] + stations(StreamShortlist.limit - 1)
        #expect(StreamShortlist(list).visible == list)
        #expect(StreamShortlist(list).others.isEmpty)
        #expect(StreamShortlist([]).visible.isEmpty)
    }

    @Test func confirmedStreamsHideTheRestOfALongList() {
        let pinned = match("pin", pinned: true), guide = match("guide", alsoIn: [.guide])
        let rest = stations(40)
        let list = StreamShortlist([pinned, guide] + rest)
        #expect(list.visible == [pinned, guide])
        #expect(list.others == rest)
        #expect(list.isConfirmed)
    }

    @Test func longListWithNothingConfirmedShowsItsStart() {
        let all = stations(40)
        let list = StreamShortlist(all)
        #expect(list.visible == Array(all.prefix(8)))
        #expect(list.others == Array(all.dropFirst(8)))
        #expect(!list.isConfirmed)
    }

    @Test func guideAndNameMatchesAreAlwaysConfirmed() {
        let all = (0..<20).map { match("g\($0)", kind: $0 < 10 ? .guide : .name) }
        #expect(StreamShortlist(all).visible == all)
    }
}
