import Foundation
import Testing

@testable import SpotterModels
@testable import SpotterSearch

@Suite struct SearchEngineTests {
    typealias F = SearchFixtures
    static let ppv = "PPV 3: Memphis Grizzlies @ Cleveland Cavaliers"

    func channels(_ query: String, _ channels: [Channel]) throws -> [String] {
        F.channelNames(try SearchEngine.searchChannels(query, snapshot: F.snapshot([F.content(channels: channels)])))
    }

    @Test func prefillMatchesSeparatedTeamWords() throws {
        let hits = try channels(
            "Grizzlies Cavaliers",
            [F.channel(Self.ppv), F.channel("Cavaliers: Memphis Grizzlies (reversed)"), F.channel("Lakers @ Celtics")])
        #expect(hits == [Self.ppv, "Cavaliers: Memphis Grizzlies (reversed)"])
        #expect(try channels("Grizzlies Cavaliers", [F.channel("Grizzlies - Cavaliers!!")]).count == 1)
    }

    @Test func partialMultiWordPrefixesMatch() throws {
        let results = try SearchEngine.searchChannels(
            "Grizzlies Cav", snapshot: F.snapshot([F.content(channels: [F.channel(Self.ppv)])]))
        #expect(F.channelNames(results) == [Self.ppv])
        // Tier 3: it outranks a group-only hit.
        let ranked = try SearchEngine.searchChannels(
            "Grizzlies Cav",
            snapshot: F.snapshot([
                F.content(channels: [F.channel("Other", group: "Grizzlies Cavs"), F.channel(Self.ppv)])
            ]))
        #expect(F.channelNames(ranked) == [Self.ppv, "Other"])
    }

    @Test(arguments: ["Grizzlies vs Cavaliers", "Grizzlies v Cavaliers", "Grizzlies at Cavaliers"])
    func versusAndAtConnectorsMatch(query: String) throws {
        #expect(try channels(query, [F.channel(Self.ppv)]) == [Self.ppv])
    }

    @Test func standaloneConnectorsAndSingleLettersAreNotDropped() throws {
        #expect(try channels("v", [F.channel("V Network"), F.channel("ABC")]) == ["V Network"])
        #expect(try channels("at", [F.channel("AT Channel"), F.channel("Cavs")]) == ["AT Channel"])
        #expect(try channels("A & M", [F.channel("Texas A&M Football"), F.channel("Texas Tech")]) == ["Texas A&M Football"])
        // Only connectors: not dropped, so a connector-free name does not match.
        #expect(try channels("vs at", [F.channel("Cavaliers")]).isEmpty)
        #expect(try channels("  ", [F.channel("Cavaliers")]).isEmpty)
    }

    @Test func everyTokenRequired() throws {
        #expect(try channels("Grizzlies Cavaliers", [F.channel("Memphis Grizzlies"), F.channel("Cavaliers Pregame")]).isEmpty)
    }

    @Test func localizedNamesAndPlusTokens() throws {
        #expect(try channels("MONTREAL canadiens", [F.channel("Montréal Canadiens")]).count == 1)
        #expect(try channels("espn+", [F.channel("ESPN Plus 4"), F.channel("ESPN 2")]) == ["ESPN Plus 4"])
        #expect(try channels("espn plus", [F.channel("ESPN+ 4")]) == ["ESPN+ 4"])
        #expect(try channels("Texas A&M", [F.channel("Texas A and M")]) == ["Texas A and M"])
    }

    @Test func blankIsEmpty() throws {
        let snapshot = F.snapshot([F.content(channels: [F.channel("A")])])
        #expect(try SearchEngine.search("", snapshot: snapshot, now: F.now, calendar: F.calendar) == .empty)
        #expect(try SearchEngine.search(" \n\t", snapshot: snapshot, now: F.now, calendar: F.calendar) == .empty)
    }

    @Test func oneCharacterIsAllowed() throws {
        #expect(try channels("q", [F.channel("QVC"), F.channel("ABC")]) == ["QVC"])
    }

    @Test func tierOrderingAndGroupOnlyRanksLast() throws {
        let hits = try channels(
            "espn",
            [
                F.channel("Sports", key: "g1", group: "ESPN Networks"),  // group only (tier 4)
                F.channel("My ESPN HD", key: "c2"),  // tier 2 (contains)
                F.channel("ESPN", key: "c3"),  // tier 1
                F.channel("Mixed", key: "c4", tvgName: "x", group: "ESPN 2"),  // tier 4
                F.channel("Plain ESPN Extra", key: "c5", tvgName: "Foo"),  // tier 2
            ])
        #expect(hits == ["ESPN", "My ESPN HD", "Plain ESPN Extra", "Sports", "Mixed"])
        // A mixed name/group token hit stays in tier 4, behind primary-only hits.
        let mixed = try channels(
            "Grizzlies NBA",
            [F.channel("Grizzlies Live", group: "NBA League Pass"), F.channel("NBA Grizzlies Game")])
        #expect(mixed == ["NBA Grizzlies Game", "Grizzlies Live"])
    }

    @Test func noURLOrProgrammeSearch() throws {
        let programme = Programme(
            guideChannelID: "g", start: F.now, stop: F.hours(2), title: "Grizzlies Cavaliers",
            subtitle: "Grizzlies Cavaliers", summary: "Grizzlies Cavaliers")
        let source = F.content(
            channels: [F.channel("Plain", url: "http://grizzlies.example.invalid/cavaliers?password=hunter2")],
            programmes: [programme])
        let results = try SearchEngine.searchChannels("grizzlies", snapshot: F.snapshot([source]))
        #expect(results.channels.isEmpty)
        #expect(try SearchEngine.searchChannels("hunter2", snapshot: F.snapshot([source])).channels.isEmpty)
    }

    @Test func sourcePriorityAndPlaylistTiesAreStable() throws {
        let lowPriority = F.content(F.sourceB, name: "B", order: 1, channels: [F.channel("ESPN HD", source: F.sourceB)])
        let highPriority = F.content(
            F.sourceA, name: "A", order: 0,
            channels: [F.channel("ESPN One", key: "1"), F.channel("ESPN Two", key: "2")])
        // Supplied out of priority order.
        let results = try SearchEngine.searchChannels("espn", snapshot: F.snapshot([lowPriority, highPriority]))
        #expect(F.channelNames(results) == ["ESPN One", "ESPN Two", "ESPN HD"])
        #expect(results.channels.map(\.sourceName) == ["A", "A", "B"])
    }

    @Test func betterHitBeyondCapStillWins() throws {
        var list = (0..<80).map { F.channel("The Big ESPN Show \($0)", key: "t2-\($0)") }
        list.append(F.channel("ESPN", key: "exact"))
        let results = try SearchEngine.searchChannels("espn", snapshot: F.snapshot([F.content(channels: list)]))
        #expect(results.channels.count == SearchEngine.channelLimit)
        #expect(results.channels.first?.channel.name == "ESPN")
        #expect(results.hasMoreChannels)
    }

    @Test func duplicateChannelIDsKeepFirstPlaylistOccurrence() throws {
        let first = F.channel("ESPN First", key: "dup")
        let second = F.channel("ESPN Second", key: "dup")
        let sameNameOtherSource = F.channel("ESPN First", key: "dup", source: F.sourceB)
        let results = try SearchEngine.searchChannels(
            "espn",
            snapshot: F.snapshot([
                F.content(channels: [first, second]),
                F.content(F.sourceB, name: "B", order: 1, channels: [sameNameOtherSource]),
            ]))
        #expect(F.channelNames(results) == ["ESPN First", "ESPN First"])
        #expect(Set(results.channels.map(\.id)).count == 2)
    }

    @Test func expiredRawLiveGameIsNotNextGameOverLaterScheduledGame() throws {
        let celtics = F.competitor(id: "bos", name: "Boston Celtics", abbr: "BOS")
        let lakers = F.competitor(id: "lal", name: "Los Angeles Lakers", abbr: "LAL")
        let knicks = F.competitor(id: "nyk", name: "New York Knicks", abbr: "NYK")
        // NBA window is 5 h: started 6 h ago, still raw live.
        let ghost = F.game(id: "ghost", start: F.hours(-6), state: .live, away: celtics, home: lakers)
        let later = F.game(id: "later", start: F.hours(3), away: knicks, home: celtics)
        let results = try SearchEngine.searchSchedule("Celtics", games: [ghost, later], now: F.now, calendar: F.calendar)
        #expect(results.teams.first?.nextGame?.id == "later")

        // An in-window live game still wins as before.
        let fresh = F.game(id: "fresh", start: F.hours(-1), state: .live, away: celtics, home: lakers)
        let live = try SearchEngine.searchSchedule("Celtics", games: [fresh, later], now: F.now, calendar: F.calendar)
        #expect(live.teams.first?.nextGame?.id == "fresh")
    }

    @Test func expiredRawLiveGameRanksWithUnknownNotLive() throws {
        let celtics = F.competitor(id: "bos", name: "Boston Celtics", abbr: "BOS")
        let lakers = F.competitor(id: "lal", name: "Los Angeles Lakers", abbr: "LAL")
        let ghost = F.game(id: "ghost", start: F.hours(-6), state: .live, away: celtics, home: lakers)
        let scheduled = F.game(id: "sched", start: F.hours(3), away: celtics, home: lakers)
        let final = F.game(id: "final", start: F.hours(-8), state: .final, away: celtics, home: lakers)
        let results = try SearchEngine.searchSchedule(
            "Celtics Lakers", games: [ghost, final, scheduled], now: F.now, calendar: F.calendar)
        // scheduled (1) < final (2) < expired raw-live (3, same as unknown).
        #expect(results.games.map(\.id) == ["sched", "final", "ghost"])
    }

    @Test func normalizedQueryPreservesRankingSignificantPunctuation() {
        #expect(SearchEngine.normalizedQuery("  Montréal  Canadiens \n") == "montreal  canadiens")
        #expect(SearchEngine.normalizedQuery("ESPN+") == "espn+")
        #expect(SearchEngine.normalizedQuery("A & M") != SearchEngine.normalizedQuery("A M"))
    }
}
