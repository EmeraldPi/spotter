import Foundation
import SpotterModels
import Testing

@testable import ESPNClient

@Suite struct ScheduleMergeTests {
    private static func league(_ sport: Sport, _ slug: String) -> League {
        League(id: "\(sport.rawValue)/\(slug)", sport: sport, slug: slug, name: slug, abbreviation: slug)
    }

    private static func competitor(_ id: String, home: Bool) -> Competitor {
        Competitor(
            key: TeamKey(leagueID: "x", teamID: id), displayName: id, shortName: id, abbreviation: id,
            location: nil, colorHex: nil, alternateColorHex: nil, logoURL: nil, logoDarkURL: nil, score: nil,
            isHome: home)
    }

    private static func game(
        _ id: String, _ league: League, start: TimeInterval = 0, detail: String = "old", state: GameState = .scheduled
    ) -> Game {
        Game(
            id: id, league: league, startDate: Date(timeIntervalSince1970: start), name: id, shortName: id,
            status: GameStatus(state: state, shortDetail: detail, detail: detail),
            away: competitor("a\(id)", home: false), home: competitor("h\(id)", home: true), broadcasts: [])
    }

    private let nba = league(.basketball, "nba")
    private let wnba = league(.basketball, "wnba")
    private let epl = league(.soccer, "eng.1")
    private let laliga = league(.soccer, "esp.1")

    private func result(_ games: [Game], failed: [LeagueQuery]) -> ScheduleFetchResult {
        ScheduleFetchResult(games: games, failedQueries: failed, attemptedQueryCount: 5)
    }

    private let atp = league(.tennis, "atp")

    @Test func finalProtectionIsPerGameAndAllowsCorrectionsAndDiscovery() {
        let final = Self.game("a", nba, state: .final)
        let corrected = Self.game("a", nba, detail: "corrected", state: .final)
        let other = Self.game("b", nba, state: .live)
        for state in [GameState.live, .scheduled, .unknown] {
            let incoming = Self.game("a", nba, state: state)
            let merged = ScheduleMerge.mergingPoll(cached: [final, Self.game("b", nba)], polled: [incoming, other])
            #expect(merged.contains(final))
            #expect(merged.contains(other))
        }
        #expect(ScheduleMerge.mergingPoll(cached: [final], polled: [corrected]) == [corrected])
        let live = Self.game("a", nba, state: .live)
        // #05 D2 flip: a non-final discovery copy must not revive a confirmed final;
        // only a corrected final (above) may replace it.
        #expect(ScheduleMerge.mergingPartialResult(cached: [final], result: result([live], failed: [])) == [final])
        for state in [GameState.scheduled, .unknown] {
            let incoming = Self.game("a", nba, state: state)
            #expect(ScheduleMerge.mergingPartialResult(cached: [final], result: result([incoming], failed: [])) == [final])
        }
    }

    @Test func freshFetchStillHealsExpiredGhost() {
        let query = LeagueQuery(sport: .soccer, leagueSlug: nil)
        let ghost = Game(
            id: "ghost", league: epl, startDate: Date(timeIntervalSince1970: 0), name: "g", shortName: "g",
            status: GameStatus(state: .live, shortDetail: "PEN", detail: "Penalties"),
            away: Self.competitor("a", home: false), home: Self.competitor("h", home: true), broadcasts: [])
        let healed = Game(
            id: "ghost", league: epl, startDate: ghost.startDate, name: "g", shortName: "g",
            status: GameStatus(state: .final, shortDetail: "FT", detail: "Full Time"),
            away: ghost.away, home: ghost.home, broadcasts: [])
        // The query still fails: the cached ghost is kept untouched (interpretation only), and nothing is rewritten.
        let kept = ScheduleMerge.mergingPartialResult(cached: [ghost], result: result([], failed: [query]))
        #expect(kept == [ghost])
        #expect(kept[0].status.state == .live)
        // A fresh copy replaces it.
        let merged = ScheduleMerge.mergingPartialResult(cached: [ghost], result: result([healed], failed: [query]))
        #expect(merged == [healed])
        #expect(merged[0].status.state == .final)
        #expect(ScheduleMerge.mergingPoll(cached: [healed], polled: [ghost]) == [healed])
        #expect(ScheduleMerge.mergingPoll(cached: [ghost], polled: [healed]) == [healed])
    }

    /// A poll carries tennis scores as set lines; they must replace the stored ones along with the set number.
    @Test func pollAdoptsTennisSetLines() {
        func match(_ league: League, _ away: String?, _ home: String?, _ detail: String) -> Game {
            func player(_ id: String, _ score: String?, home: Bool) -> Competitor {
                Competitor(
                    key: TeamKey(leagueID: league.id, teamID: id), displayName: id, shortName: id, abbreviation: id,
                    location: nil, colorHex: nil, alternateColorHex: nil, logoURL: nil, logoDarkURL: nil, score: score,
                    isHome: home)
            }
            return Game(
                id: "918-2027~187712", league: league, startDate: Date(timeIntervalSince1970: 0), name: "m", shortName: "m",
                status: GameStatus(state: .live, shortDetail: detail, detail: detail),
                away: player("a", away, home: false), home: player("h", home, home: true), broadcasts: [])
        }
        func scores(_ league: League, cached: (String?, String?), polled: (String?, String?)) -> [String?] {
            let merged = ScheduleMerge.mergingPoll(
                cached: [match(league, cached.0, cached.1, "2nd")], polled: [match(league, polled.0, polled.1, "3rd")])
            #expect(merged.first?.status.shortDetail == "3rd")
            return [merged.first?.away.score, merged.first?.home.score]
        }
        let line = ("3-6 7-6(7-5) 5-6", "6-3 6-7(5-7) 6-5")
        #expect(scores(atp, cached: (nil, nil), polled: line) == [line.0, line.1])
        #expect(scores(atp, cached: ("3-6", "6-3"), polled: line) == [line.0, line.1])
        #expect(scores(atp, cached: ("3-6", "6-3"), polled: ("6-7(5) 1-0(10-5)", "7-6(5) 0-1(5-10)"))
            == ["6-7(5) 1-0(10-5)", "7-6(5) 0-1(5-10)"])
        for junk in ["", "N/A", "3-6 ?", "3-6 7-", "-", "3-6(", "3--6"] {
            #expect(scores(atp, cached: ("3-6", "6-3"), polled: (junk, junk)) == ["3-6", "6-3"])
        }
        #expect(scores(nba, cached: ("21", "14"), polled: ("3-6", "6-3")) == ["21", "14"])
    }

    @Test func pollDropsPreSplitTennisEntryWhenCompositeIdsArrive() {
        let cached = [Self.game("339-2026", atp, start: 1), Self.game("n1", nba, start: 2)]
        let polled = [Self.game("339-2026~1", atp, start: 3), Self.game("339-2026~2", atp, start: 4)]
        let merged = ScheduleMerge.mergingPoll(cached: cached, polled: polled)
        #expect(merged.map(\.id) == ["n1", "339-2026~1", "339-2026~2"])
    }

    @Test func partialResultDropsPreSplitTennisEntryWhenCompositeIdsArrive() {
        let cached = [Self.game("339-2026", atp, start: 1)]
        let fresh = [Self.game("339-2026~1", atp, start: 3)]
        let merged = ScheduleMerge.mergingPartialResult(
            cached: cached, result: result(fresh, failed: [LeagueQuery(sport: .tennis, leagueSlug: nil)]))
        #expect(merged.map(\.id) == ["339-2026~1"])
    }

    @Test func partialFailureKeepsFailedLeagueCachedGames() {
        let cached = [Self.game("n1", nba, start: 1), Self.game("w1", wnba, start: 2)]
        let fresh = [Self.game("w1", wnba, start: 2, detail: "new")]
        let merged = ScheduleMerge.mergingPartialResult(
            cached: cached, result: result(fresh, failed: [LeagueQuery(sport: .basketball, leagueSlug: "nba")]))
        #expect(merged.map(\.id) == ["n1", "w1"])
        #expect(merged.first { $0.id == "w1" }?.status.detail == "new")
    }

    @Test func discoveryFailureKeepsAllCachedGamesOfSport() {
        let cached = [Self.game("e1", epl, start: 1), Self.game("l1", laliga, start: 2), Self.game("n1", nba, start: 3)]
        let merged = ScheduleMerge.mergingPartialResult(
            cached: cached,
            result: result([Self.game("n1", nba, start: 3)], failed: [LeagueQuery(sport: .soccer, leagueSlug: nil)]))
        #expect(merged.map(\.id) == ["e1", "l1", "n1"])
    }

    @Test func successfulLeaguesAreReplaced() {
        let cached = [Self.game("n1", nba, start: 1), Self.game("n2", nba, start: 2), Self.game("e1", epl, start: 3)]
        let fresh = [Self.game("n1", nba, start: 1, detail: "new")]
        let merged = ScheduleMerge.mergingPartialResult(
            cached: cached, result: result(fresh, failed: [LeagueQuery(sport: .soccer, leagueSlug: nil)]))
        #expect(merged.map(\.id) == ["n1", "e1"])
    }

    @Test func pollMergeReplacesByIDKeepsOthersAndSorts() {
        let cached = [Self.game("a", nba, start: 5), Self.game("b", epl, start: 1)]
        let polled = [Self.game("a", nba, start: 5, detail: "new"), Self.game("c", nba, start: 3)]
        let merged = ScheduleMerge.mergingPoll(cached: cached, polled: polled)
        #expect(merged.map(\.id) == ["b", "c", "a"])
        #expect(merged.first { $0.id == "a" }?.status.detail == "new")
    }
}
