import Foundation
import Testing
@testable import SpotterModels

@Suite struct MatchModelsTests {
    let source = SourceID.new()

    func match(_ name: String, kind: MatchKind, alsoIn: [MatchKind] = []) -> StreamMatch {
        let channel = Channel(
            id: ChannelID(sourceID: source, key: name), sourceID: source, name: name, normalizedName: name,
            streamURL: URL(string: "http://example.invalid/\(name)")!)
        return StreamMatch(
            channel: channel, sourceName: "S", sourceOrder: 0, kind: kind, score: 1, network: nil, programme: nil,
            alsoIn: alsoIn, isPinned: false)
    }

    @Test func bestPrefersNationalThenLocalThenGuideThenName() {
        let n = match("n", kind: .broadcast), l = match("l", kind: .broadcast)
        let g = match("g", kind: .guide), m = match("m", kind: .name)
        #expect(GameMatches(gameID: "x", national: [n], local: [l], guide: [g], name: [m]).best == n)
        #expect(GameMatches(gameID: "x", national: [], local: [l], guide: [g], name: [m]).best == l)
        #expect(GameMatches(gameID: "x", national: [], local: [], guide: [g], name: [m]).best == g)
        #expect(GameMatches(gameID: "x", national: [], local: [], guide: [], name: [m]).best == m)
    }

    @Test func confirmedLocalStationLeadsUnconfirmedNationalOnes() {
        let n = match("n", kind: .broadcast), l1 = match("l1", kind: .broadcast)
        let l2 = match("l2", kind: .broadcast, alsoIn: [.guide])
        let matches = GameMatches(gameID: "x", national: [n], local: [l2, l1], guide: [], name: [])
        #expect(matches.broadcast == [l2, n, l1])
        #expect(matches.best == l2)
    }

    @Test func firstNonEmptyKindIsNilWhenEmpty() {
        #expect(GameMatches.empty(gameID: "x").firstNonEmptyKind == nil)
        #expect(GameMatches.empty(gameID: "x").best == nil)
        let g = match("g", kind: .guide), m = match("m", kind: .name)
        #expect(GameMatches(gameID: "x", national: [], local: [], guide: [g], name: [m]).firstNonEmptyKind == .guide)
        #expect(GameMatches(gameID: "x", national: [], local: [], guide: [], name: [m]).firstNonEmptyKind == .name)
        #expect(GameMatches(gameID: "x", national: [match("n", kind: .broadcast)], local: [], guide: [], name: []).firstNonEmptyKind == .broadcast)
    }

    @Test func streamCountCountsAChannelInTwoListsOnce() {
        let both = match("a", kind: .broadcast, alsoIn: [.name])
        let alsoName = match("a", kind: .name, alsoIn: [.broadcast])
        let other = match("b", kind: .guide)
        let matches = GameMatches(gameID: "x", national: [both], local: [], guide: [other], name: [alsoName])
        #expect(matches.streamCount == 2)
        #expect(matches.broadcast == [both])
        #expect(matches.list(.guide) == [other])
        #expect(matches.list(.name) == [alsoName])
    }

    @Test func overridesRoundTripThroughJSON() throws {
        var overrides = MatchOverrides()
        let channel = ChannelID(sourceID: source, key: "c")
        overrides.pin(channel, sourceID: source, networkKey: "espn")
        overrides.exclude(channel, gameID: "g", now: Date(timeIntervalSince1970: 1000))
        let decoded = try JSONDecoder().decode(MatchOverrides.self, from: JSONEncoder().encode(overrides))
        #expect(decoded == overrides)
    }

    @Test func overridesDecodeMissingArraysAsEmpty() throws {
        let decoded = try JSONDecoder().decode(MatchOverrides.self, from: Data("{}".utf8))
        #expect(decoded.pins.isEmpty && decoded.exclusions.isEmpty)
    }

    @Test func secondPinReplacesFirst() {
        var overrides = MatchOverrides()
        let a = ChannelID(sourceID: source, key: "a"), b = ChannelID(sourceID: source, key: "b")
        overrides.pin(a, sourceID: source, networkKey: "espn")
        overrides.pin(b, sourceID: source, networkKey: "espn")
        #expect(overrides.pins.count == 1)
        #expect(overrides.pinnedChannel(networkKey: "espn", sourceID: source) == b)
        overrides.unpin(networkKey: "espn", sourceID: source)
        #expect(overrides.pinnedChannel(networkKey: "espn", sourceID: source) == nil)
    }

    @Test func excludingTwiceKeepsOneEntry() {
        var overrides = MatchOverrides()
        let a = ChannelID(sourceID: source, key: "a")
        overrides.exclude(a, gameID: "g", now: Date(timeIntervalSince1970: 1))
        overrides.exclude(a, gameID: "g", now: Date(timeIntervalSince1970: 2))
        #expect(overrides.exclusions.count == 1)
        #expect(overrides.isExcluded(a, gameID: "g"))
        #expect(!overrides.isExcluded(a, gameID: "other"))
    }

    @Test func pruneDropsOnlyEntriesOlderThanCutoff() {
        var overrides = MatchOverrides()
        let a = ChannelID(sourceID: source, key: "a")
        overrides.exclude(a, gameID: "old", now: Date(timeIntervalSince1970: 100))
        overrides.exclude(a, gameID: "edge", now: Date(timeIntervalSince1970: 200))
        overrides.exclude(a, gameID: "new", now: Date(timeIntervalSince1970: 300))
        overrides.pruneExclusions(before: Date(timeIntervalSince1970: 200))
        #expect(overrides.exclusions.map(\.gameID) == ["edge", "new"])
    }
}
