import Foundation
import Playback
import SpotterModels
import Testing
@testable import Spotter

@MainActor @Suite struct MultiviewPickerContentTests {
    typealias F = PlaybackAppFixtures

    private func game(_ id: String, shortName: String = "game") -> Game {
        let base = PreviewData.games[0]
        return Game(
            id: id, league: base.league, startDate: base.startDate, name: base.name, shortName: shortName,
            status: base.status, away: base.away, home: base.home, broadcasts: base.broadcasts)
    }

    private func match(_ key: String, kind: MatchKind) -> StreamMatch {
        StreamMatch(
            channel: F.channel(key), sourceName: "Source", sourceOrder: 0, kind: kind, score: 90, network: nil,
            programme: nil)
    }

    @Test func choicesListEachChannelOnceUnderItsFirstKind() {
        let matches = GameMatches(
            gameID: "g1", national: [match("a", kind: .broadcast)], local: [],
            guide: [match("a", kind: .guide), match("b", kind: .guide)], name: [match("b", kind: .name), match("c", kind: .name)])
        let choices = MultiviewPickerContent.choices(matches)
        #expect(choices.map(\.channel.name) == ["a", "b", "c"])
        #expect(choices.map(\.kind) == [.broadcast, .guide, .name])
    }

    @Test func currentGamePrefersLatestThenRetained() {
        let latest = game("g1")
        let retained = game("g1", shortName: "old")
        #expect(MultiviewPickerContent.currentGame(gameID: "g1", schedule: [latest], retained: retained) == latest)
        #expect(MultiviewPickerContent.currentGame(gameID: "g1", schedule: [], retained: retained) == retained)
        #expect(MultiviewPickerContent.currentGame(gameID: "g2", schedule: [], retained: retained) == nil)
        #expect(MultiviewPickerContent.currentGame(gameID: "g1", schedule: [], retained: nil) == nil)
    }

    @Test func otherGamesAreMatchedOnlyExcludeCurrentAndKeepScheduleOrder() {
        let a = game("a"), b = game("b"), c = game("c")
        let results: [String: GameMatches] = [
            "a": GameMatches(gameID: "a", national: [match("x", kind: .broadcast)], local: [], guide: [], name: []),
            "b": .empty(gameID: "b"),
            "c": GameMatches(gameID: "c", national: [], local: [], guide: [], name: [match("y", kind: .name)]),
        ]
        let others = MultiviewPickerContent.otherGames(schedule: [a, b, c], excluding: "c", matches: { results[$0] })
        #expect(others.map(\.id) == ["a"])
    }

    @Test func contentUsesMatchesThenFallbackThenEmpty() {
        let matches = GameMatches(gameID: "g", national: [], local: [], guide: [match("x", kind: .guide)], name: [])
        let fallback = F.request("f1", "f2")
        #expect(MultiviewPickerContent.content(matches: matches, fallback: fallback) == .matches)
        #expect(MultiviewPickerContent.content(matches: nil, fallback: fallback) == .fallback)
        #expect(MultiviewPickerContent.content(matches: .empty(gameID: "g"), fallback: fallback) == .fallback)
        #expect(MultiviewPickerContent.content(matches: nil, fallback: nil) == .empty)
        #expect(MultiviewPickerContent.content(matches: .empty(gameID: "g"), fallback: nil) == .empty)
    }

    @Test func fallbackRequestKeepsKindGameAndForwardOrder() throws {
        let original = F.request("f1", "f2", "f3")
        let picked = try #require(MultiviewPickerContent.fallbackRequest(original, selecting: F.id("f2")))
        #expect(picked.kind == original.kind)
        #expect(picked.queue.current.id == F.id("f2"))
        #expect(picked.queue.remainingCandidates.map(\.id) == [F.id("f2"), F.id("f3")])
        #expect(picked.id != original.id)
    }

    @Test func fallbackRequestCannotReachPrunedOrUnknownChannels() {
        var original = F.request("f1", "f2", "f3")
        original.queue.reconcile(
            channelsByID: F.lookup(["f1", "f3"]), enabledSources: [F.sourceA], completeSources: [F.sourceA])
        #expect(MultiviewPickerContent.fallbackRequest(original, selecting: F.id("f2")) == nil)
        #expect(MultiviewPickerContent.fallbackRequest(original, selecting: F.id("zzz")) == nil)
        #expect(MultiviewPickerContent.fallbackRequest(original, selecting: F.id("f3")) != nil)
    }

    @Test func fallbackOffersOnlyValidatedCandidatesNotThoseRetainedFromIncompleteSources() throws {
        var original = F.request("f1", "f2", "f3")
        // Snapshot lacks f2 but the source is not complete: f2 stays in the queue, unvalidated.
        original.queue.reconcile(
            channelsByID: F.lookup(["f1", "f3"]), enabledSources: [F.sourceA], completeSources: [])
        #expect(original.queue.remainingCandidates.map(\.id) == [F.id("f1"), F.id("f2"), F.id("f3")])
        #expect(MultiviewPickerContent.fallbackRequest(original, selecting: F.id("f2")) == nil)
        let picked = try #require(MultiviewPickerContent.fallbackRequest(original, selecting: F.id("f3")))
        #expect(picked.queue.remainingCandidates.map(\.id) == [F.id("f3")])
        #expect(MultiviewPickerContent.content(matches: nil, fallback: original) == .fallback)
        // Nothing validated at all: explanatory empty state rather than an unusable list.
        var none = F.request("f1")
        none.queue.reconcile(channelsByID: [:], enabledSources: [F.sourceA], completeSources: [])
        #expect(MultiviewPickerContent.content(matches: nil, fallback: none) == .empty)
    }

    @Test func occupiedChannelsExcludeTheTilesOwn() {
        let tiles = [(id: UUID(), channel: F.id("a")), (id: UUID(), channel: F.id("b"))]
        let occupied = MultiviewPickerContent.occupiedChannels(tiles, excluding: tiles[0].id)
        #expect(occupied == [F.id("b")])
    }
}
