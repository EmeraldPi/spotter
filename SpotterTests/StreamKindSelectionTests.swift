import Foundation
import SpotterModels
import Testing
@testable import Spotter

struct StreamKindSelectionTests {
    private func match(_ key: String, kind: MatchKind) -> StreamMatch {
        let source = SourceID.new()
        let channel = Channel(
            id: ChannelID(sourceID: source, key: key), sourceID: source, name: key, normalizedName: key,
            streamURL: URL(string: "http://example.com/\(key)")!)
        return StreamMatch(
            channel: channel, sourceName: "S", sourceOrder: 0, kind: kind, score: 100, network: nil, programme: nil)
    }

    @Test func noChoiceAndNoResultsShowsBroadcast() {
        #expect(StreamKindSelection.displayed(chosen: nil, matches: nil) == .broadcast)
        #expect(StreamKindSelection.displayed(chosen: nil, matches: .empty(gameID: "1")) == .broadcast)
    }

    @Test func emptyBroadcastFallsThroughToFirstNonEmpty() {
        let matches = GameMatches(
            gameID: "1", national: [], local: [], guide: [match("g", kind: .guide)], name: [match("n", kind: .name)])
        #expect(StreamKindSelection.displayed(chosen: nil, matches: matches) == .guide)
        let nameOnly = GameMatches(gameID: "1", national: [], local: [], guide: [], name: [match("n", kind: .name)])
        #expect(StreamKindSelection.displayed(chosen: nil, matches: nameOnly) == .name)
    }

    @Test func userChoiceSticksEvenWhenEmpty() {
        let matches = GameMatches(gameID: "1", national: [match("a", kind: .broadcast)], local: [], guide: [], name: [])
        #expect(StreamKindSelection.displayed(chosen: .name, matches: matches) == .name)
        #expect(StreamKindSelection.displayed(chosen: .guide, matches: nil) == .guide)
    }

    @Test func broadcastWinsWhenPopulated() {
        let matches = GameMatches(
            gameID: "1", national: [], local: [match("l", kind: .broadcast)], guide: [match("g", kind: .guide)], name: [])
        #expect(StreamKindSelection.displayed(chosen: nil, matches: matches) == .broadcast)
    }
}

struct StreamKindCopyTests {
    private func stations(_ count: Int, network: String, confirmed: Bool = false) -> [StreamMatch] {
        (0..<count).map { index in
            let source = SourceID.new()
            let channel = Channel(
                id: ChannelID(sourceID: source, key: "\(index)"), sourceID: source, name: "\(index)", normalizedName: "\(index)",
                streamURL: URL(string: "http://example.com/\(index)")!)
            return StreamMatch(
                channel: channel, sourceName: "S", sourceOrder: 0, kind: .broadcast, score: 80,
                network: NetworkRef(key: network, displayName: network), programme: nil, alsoIn: confirmed ? [.guide] : [])
        }
    }

    @Test func othersTitles() {
        let title = StreamKindSelection.othersTitle
        let confirmed = stations(2, network: "CBS", confirmed: true)
        let cbs = StreamShortlist(confirmed + stations(43, network: "CBS"))
        #expect(title(cbs, false) == "Other CBS Stations · 43")
        #expect(title(cbs, true) == "Other CBS Stations · 43")
        let mixed = StreamShortlist(confirmed + stations(5, network: "CBS") + stations(5, network: "FOX"))
        #expect(title(mixed, false) == "Other Stations · 10")
        let unconfirmed = StreamShortlist(stations(20, network: "CBS"))
        #expect(title(unconfirmed, false) == "Show All · 20")
        #expect(title(unconfirmed, true) == "Show Fewer")
    }

    private func tennis(_ count: Int, basis: MatchBasis) -> [StreamMatch] {
        (0..<count).map { index in
            let source = SourceID.new()
            let channel = Channel(
                id: ChannelID(sourceID: source, key: "\(index)"), sourceID: source, name: "\(index)", normalizedName: "\(index)",
                streamURL: URL(string: "http://example.com/\(index)")!)
            return StreamMatch(
                channel: channel, sourceName: "S", sourceOrder: 0, kind: .name, score: 40, network: nil, programme: nil,
                basis: basis)
        }
    }

    @Test func tennisGroupTitles() {
        let list = StreamShortlist(tennis(1, basis: .teams) + tennis(12, basis: .tournament))
        #expect(list.visible.count == 1)
        #expect(StreamKindSelection.othersTitle(for: list, isExpanded: false) == "Other Tournament Channels · 12")
        #expect(StreamKindSelection.tennisChannelsTitle(count: 9) == "Other Tennis Channels · 9")
    }

    @Test func tennisChannelsAloneAreStillOffered() {
        let matches = GameMatches(
            gameID: "1", national: [], local: [], guide: [], name: [], tennisChannels: tennis(2, basis: .sport))
        #expect(StreamsStatus.resolve(hasSources: true, hasEnabledSources: true, isPending: false, matches: matches) == .ready)
        #expect(MultiviewPickerContent.content(matches: matches, fallback: nil) == .matches)
        #expect(GamePlaybackEntry.watch(game: PreviewData.liveGame, matches: matches) == nil)
        let request = GamePlaybackEntry.play(game: PreviewData.liveGame, match: matches.tennisChannels[0], matches: matches)
        #expect(request.queue.loadableRemainingCandidates.map(\.id) == matches.tennisChannels.map(\.id))
    }

    @Test func emptyMessages() {
        #expect(StreamKindSelection.emptyMessage(for: .broadcast) == "No channels match this game's networks.")
        #expect(StreamKindSelection.emptyMessage(for: .guide) == "No guide listings mention both teams.")
        #expect(StreamKindSelection.emptyMessage(for: .name) == "No channel names mention both teams.")
    }
}
