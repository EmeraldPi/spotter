import Foundation
import SpotterModels
import Testing

@testable import ESPNClient

/// Live Score Freshness #04: a poll may update play (state, clock, scores) but must not silently
/// redefine the fixture. Scores map by team ID even when a payload reverses home/away; discovery
/// orientation, identity and broadcast metadata survive until trusted full discovery replaces them.
@Suite struct ScheduleMergeTeamIDTests {
    // Synthetic MTSU–Auburn-style fixture (event 401920802 in the research): team IDs are stand-ins.
    private static let eventID = "401920802"
    private static let auburnID = "2"
    private static let mtsuID = "2417"
    private static let start = Date(timeIntervalSince1970: 1_800_000_000)

    private let collegeFootball = League(
        id: "football/college-football", sport: .football, slug: "college-football",
        name: "NCAA Football", abbreviation: "NCAAF")
    private let nfl = League(
        id: "football/nfl", sport: .football, slug: "nfl", name: "NFL", abbreviation: "NFL")

    private func competitor(
        _ teamID: String, name: String, score: String?, isHome: Bool, leagueID: String,
        logo: String? = nil, logoDark: String? = nil
    ) -> Competitor {
        Competitor(
            key: TeamKey(leagueID: leagueID, teamID: teamID), displayName: name, shortName: name,
            abbreviation: name, location: nil, colorHex: nil, alternateColorHex: nil,
            logoURL: logo.flatMap(URL.init(string:)), logoDarkURL: logoDark.flatMap(URL.init(string:)),
            score: score, isHome: isHome)
    }

    private var discoveryBroadcasts: [Broadcast] {
        [
            Broadcast(
                name: "ABC", shortName: "ABC", callLetters: nil, slug: "abc", medium: .tv,
                isNational: true, priority: 1),
            Broadcast(
                name: "ABC 7 New York", shortName: "WABC", callLetters: "WABC-TV", slug: nil,
                medium: .tv, isNational: false, priority: 2),
        ]
    }

    /// Discovery orientation: Auburn home (24), MTSU away (10), rich logos and broadcasts.
    private func discoveryGame(state: GameState = .live, detail: String = "Q3 5:00") -> Game {
        Game(
            id: Self.eventID, league: collegeFootball, startDate: Self.start,
            name: "MTSU at Auburn", shortName: "MTSU @ AUB",
            status: GameStatus(state: state, shortDetail: "Q3", detail: detail),
            away: competitor(
                Self.mtsuID, name: "MTSU", score: state == .scheduled ? nil : "10", isHome: false,
                leagueID: collegeFootball.id,
                logo: "https://example.invalid/mtsu.png", logoDark: "https://example.invalid/mtsu-dark.png"),
            home: competitor(
                Self.auburnID, name: "Auburn", score: state == .scheduled ? nil : "24", isHome: true,
                leagueID: collegeFootball.id,
                logo: "https://example.invalid/auburn.png",
                logoDark: "https://example.invalid/auburn-dark.png"),
            broadcasts: discoveryBroadcasts)
    }

    /// Tick-48 style scoreboard payload: sides reversed, sparse (no logos, degraded broadcasts).
    private func swappedSparseUpdate(
        auburnScore: String? = "24", mtsuScore: String? = "10", detail: String = "Q3 4:59"
    ) -> Game {
        Game(
            id: Self.eventID, league: collegeFootball, startDate: Self.start.addingTimeInterval(60),
            name: "Auburn at MTSU", shortName: "AUB @ MTSU",
            status: GameStatus(state: .live, shortDetail: "Q3", detail: detail),
            away: competitor(
                Self.auburnID, name: "Auburn Tigers", score: auburnScore, isHome: false,
                leagueID: collegeFootball.id),
            home: competitor(
                Self.mtsuID, name: "Middle Tennessee", score: mtsuScore, isHome: true,
                leagueID: collegeFootball.id),
            broadcasts: [
                Broadcast(
                    name: "ESPN+", shortName: "ESPN+", callLetters: nil, slug: nil,
                    medium: .streaming, isNational: true, priority: 9)
            ])
    }

    @Test func swappedSidesScoresMapByTeamIDAndDiscoveryMetadataSurvives() {
        let cached = discoveryGame()
        let merged = ScheduleMerge.mergingPoll(cached: [cached], polled: [swappedSparseUpdate()])
        let game = merged.first { $0.id == Self.eventID }
        #expect(game?.home.key == cached.home.key)
        #expect(game?.away.key == cached.away.key)
        #expect(game?.home.isHome == true && game?.away.isHome == false)
        // Scores travel with their team, not with the (reversed) home/away slot.
        #expect(game?.home.score == "24")
        #expect(game?.away.score == "10")
        // Clock/state adopted from the valid update.
        #expect(game?.status.state == .live)
        #expect(game?.status.detail == "Q3 4:59")
        // Discovery identity and metadata are not erased by the sparse payload.
        #expect(game?.home.displayName == "Auburn")
        #expect(game?.away.displayName == "MTSU")
        #expect(game?.home.logoURL == cached.home.logoURL)
        #expect(game?.home.logoDarkURL == cached.home.logoDarkURL)
        #expect(game?.away.logoURL == cached.away.logoURL)
        #expect(game?.away.logoDarkURL == cached.away.logoDarkURL)
        #expect(game?.broadcasts == cached.broadcasts)
        #expect(game?.name == cached.name)
        #expect(game?.shortName == cached.shortName)
        #expect(game?.league == cached.league)
        #expect(game?.startDate == cached.startDate)
    }

    @Test func recoveryTickAfterSwapKeepsOrientationAndAppliesNewScore() {
        let cached = discoveryGame()
        let tick48 = ScheduleMerge.mergingPoll(cached: [cached], polled: [swappedSparseUpdate()])
        // Tick 49: orientation back to normal, MTSU has scored (10 -> 17).
        let recovered = Game(
            id: Self.eventID, league: collegeFootball, startDate: Self.start,
            name: "MTSU at Auburn", shortName: "MTSU @ AUB",
            status: GameStatus(state: .live, shortDetail: "Q3", detail: "Q3 4:12"),
            away: competitor(
                Self.mtsuID, name: "Middle Tennessee", score: "17", isHome: false,
                leagueID: collegeFootball.id),
            home: competitor(
                Self.auburnID, name: "Auburn Tigers", score: "24", isHome: true,
                leagueID: collegeFootball.id),
            broadcasts: [])
        let merged = ScheduleMerge.mergingPoll(cached: tick48, polled: [recovered])
        let game = merged.first { $0.id == Self.eventID }
        #expect(game?.home.key == cached.home.key && game?.home.score == "24")
        #expect(game?.away.key == cached.away.key && game?.away.score == "17")
        #expect(game?.status.detail == "Q3 4:12")
        #expect(game?.broadcasts == cached.broadcasts)
        #expect(game?.home.logoDarkURL == cached.home.logoDarkURL)
    }

    @Test func baselineFixtureSwapMapsScoresByTeam() throws {
        let cachedGames = try ESPNHeaderDecoder.decode(loadFixture("baseline-live"))
        let cached = try #require(cachedGames.first { $0.id == "401932185" })
        // Same fixture, sides reversed at 40' (Bradford home 0, Manchester City away 2 by team).
        let swapped = Game(
            id: cached.id, league: cached.league, startDate: cached.startDate, name: cached.name,
            shortName: cached.shortName,
            status: GameStatus(state: .live, shortDetail: "40'", detail: "40'"),
            away: competitor(
                cached.home.key.teamID, name: cached.home.displayName, score: cached.home.score,
                isHome: false, leagueID: cached.league.id),
            home: competitor(
                cached.away.key.teamID, name: cached.away.displayName, score: cached.away.score,
                isHome: true, leagueID: cached.league.id),
            broadcasts: [])
        let merged = ScheduleMerge.mergingPoll(cached: [cached], polled: [swapped])
        let game = merged.first { $0.id == cached.id }
        #expect(game?.home.key == cached.home.key)
        #expect(game?.home.score == "0")
        #expect(game?.away.score == "2")
        #expect(game?.status.shortDetail == "40'")
    }

    @Test func wrongTeamIncomingLeavesCachedGameUntouched() {
        let cached = discoveryGame()
        var wrong = swappedSparseUpdate()
        wrong = Game(
            id: wrong.id, league: wrong.league, startDate: wrong.startDate, name: wrong.name,
            shortName: wrong.shortName, status: wrong.status,
            away: wrong.away,
            home: competitor(
                "9999", name: "Other Team", score: "3", isHome: true, leagueID: collegeFootball.id),
            broadcasts: [])
        #expect(ScheduleMerge.mergingPoll(cached: [cached], polled: [wrong]) == [cached])
    }

    @Test func wrongLeagueIncomingLeavesCachedGameUntouched() {
        let cached = discoveryGame()
        let wrongLeague = Game(
            id: Self.eventID, league: nfl, startDate: Self.start, name: "MTSU at Auburn",
            shortName: "MTSU @ AUB",
            status: GameStatus(state: .live, shortDetail: "Q3", detail: "Q3 4:59"),
            away: competitor(
                Self.mtsuID, name: "MTSU", score: "10", isHome: false, leagueID: nfl.id),
            home: competitor(
                Self.auburnID, name: "Auburn", score: "24", isHome: true, leagueID: nfl.id),
            broadcasts: [])
        #expect(ScheduleMerge.mergingPoll(cached: [cached], polled: [wrongLeague]) == [cached])
    }

    @Test func duplicateOrMissingTeamKeysLeaveCachedGameUntouched() {
        let cached = discoveryGame()
        let duplicate = Game(
            id: Self.eventID, league: collegeFootball, startDate: Self.start, name: "x",
            shortName: "x", status: GameStatus(state: .live, shortDetail: "Q3", detail: "Q3 4:59"),
            away: competitor(
                Self.auburnID, name: "Auburn", score: "24", isHome: false,
                leagueID: collegeFootball.id),
            home: competitor(
                Self.auburnID, name: "Auburn", score: "24", isHome: true,
                leagueID: collegeFootball.id),
            broadcasts: [])
        #expect(ScheduleMerge.mergingPoll(cached: [cached], polled: [duplicate]) == [cached])
        let missing = Game(
            id: Self.eventID, league: collegeFootball, startDate: Self.start, name: "x",
            shortName: "x", status: GameStatus(state: .live, shortDetail: "Q3", detail: "Q3 4:59"),
            away: competitor(
                "", name: "MTSU", score: "10", isHome: false, leagueID: collegeFootball.id),
            home: competitor(
                Self.auburnID, name: "Auburn", score: "24", isHome: true,
                leagueID: collegeFootball.id),
            broadcasts: [])
        #expect(ScheduleMerge.mergingPoll(cached: [cached], polled: [missing]) == [cached])
    }

    @Test func downwardScoreCorrectionOnSameKeysIsAdoptedWithClock() {
        let cached = discoveryGame()
        let corrected = swappedSparseUpdate(auburnScore: "21", detail: "Q3 4:59")
        let merged = ScheduleMerge.mergingPoll(cached: [cached], polled: [corrected])
        let game = merged.first { $0.id == Self.eventID }
        #expect(game?.home.score == "21")
        #expect(game?.away.score == "10")
        #expect(game?.status.detail == "Q3 4:59")
        #expect(game?.broadcasts == cached.broadcasts)
    }

    @Test func clockOnlyUpdateOnSameKeysKeepsScoresAndMetadata() {
        let cached = discoveryGame()
        let clockOnly = swappedSparseUpdate(detail: "Q3 4:30")
        let merged = ScheduleMerge.mergingPoll(cached: [cached], polled: [clockOnly])
        let game = merged.first { $0.id == Self.eventID }
        #expect(game?.status.detail == "Q3 4:30")
        #expect(game?.home.score == "24" && game?.away.score == "10")
        #expect(game?.home.key == cached.home.key && game?.away.key == cached.away.key)
        #expect(game?.broadcasts == cached.broadcasts)
    }

    @Test func sparseLivePayloadLackingScoresKeepsCachedScores() {
        let cached = discoveryGame()
        let sparse = swappedSparseUpdate(auburnScore: nil, mtsuScore: nil, detail: "Q3 4:45")
        let merged = ScheduleMerge.mergingPoll(cached: [cached], polled: [sparse])
        let game = merged.first { $0.id == Self.eventID }
        #expect(game?.home.score == "24" && game?.away.score == "10")
        #expect(game?.status.detail == "Q3 4:45")
    }

    @Test func scheduledZeroZeroDoesNotManufacturePreGameScore() {
        let cached = discoveryGame(state: .scheduled, detail: "Saturday 7:00 PM")
        // Scoreboard pre-game payload: 0-0 scores, later kickoff detail, sides reversed.
        var incoming = swappedSparseUpdate(auburnScore: "0", mtsuScore: "0")
        incoming = Game(
            id: incoming.id, league: incoming.league, startDate: incoming.startDate,
            name: incoming.name, shortName: incoming.shortName,
            status: GameStatus(state: .scheduled, shortDetail: "7:30 PM", detail: "Saturday 7:30 PM"),
            away: incoming.away, home: incoming.home, broadcasts: [])
        let merged = ScheduleMerge.mergingPoll(cached: [cached], polled: [incoming])
        let game = merged.first { $0.id == Self.eventID }
        #expect(game?.status.state == .scheduled)
        #expect(game?.status.detail == "Saturday 7:30 PM")
        #expect(game?.home.score == nil && game?.away.score == nil)
        #expect(game?.home.key == cached.home.key && game?.away.key == cached.away.key)
        #expect(game?.broadcasts == cached.broadcasts)
    }

    @Test func noOpLiveUpdateProducesIdenticalGame() {
        let cached = discoveryGame()
        // Byte-for-byte same play state and metadata: merging must be an identity (no revision churn).
        let identical = discoveryGame()
        #expect(ScheduleMerge.mergingPoll(cached: [cached], polled: [identical]) == [cached])
    }

    @Test func unknownStateIncomingLeavesCachedGameUntouched() {
        let cached = discoveryGame()
        var incoming = swappedSparseUpdate()
        incoming = Game(
            id: incoming.id, league: incoming.league, startDate: incoming.startDate,
            name: incoming.name, shortName: incoming.shortName,
            status: GameStatus(state: .unknown, shortDetail: "", detail: ""),
            away: incoming.away, home: incoming.home, broadcasts: [])
        #expect(ScheduleMerge.mergingPoll(cached: [cached], polled: [incoming]) == [cached])
    }

    @Test func liveCachedScheduledIncomingSameKeysIsUncovered() {
        let cached = discoveryGame()  // live, Q3, Auburn 24 – MTSU 10
        var incoming = swappedSparseUpdate(auburnScore: "0", mtsuScore: "0", detail: "Saturday 7:00 PM")
        incoming = Game(
            id: incoming.id, league: incoming.league, startDate: incoming.startDate,
            name: incoming.name, shortName: incoming.shortName,
            status: GameStatus(state: .scheduled, shortDetail: "7:00 PM", detail: "Saturday 7:00 PM"),
            away: incoming.away, home: incoming.home, broadcasts: [])
        // Same valid keys, but a scheduled echo must not regress a live game or freshen it.
        #expect(ScheduleMerge.mergingLiveUpdate(cached: cached, incoming: incoming) == nil)
        #expect(ScheduleMerge.mergingPoll(cached: [cached], polled: [incoming]) == [cached])
    }

    @Test func pureMergeReturnsNilWhenUncoveredAndValueWhenValid() {
        let cached = discoveryGame()
        let valid = ScheduleMerge.mergingLiveUpdate(cached: cached, incoming: swappedSparseUpdate())
        #expect(valid?.home.score == "24" && valid?.away.score == "10")
        #expect(valid == ScheduleMerge.mergingPoll(cached: [cached], polled: [swappedSparseUpdate()]).first)
        var wrongLeague = swappedSparseUpdate()
        wrongLeague = Game(
            id: wrongLeague.id, league: nfl, startDate: wrongLeague.startDate, name: wrongLeague.name,
            shortName: wrongLeague.shortName, status: wrongLeague.status, away: wrongLeague.away,
            home: wrongLeague.home, broadcasts: [])
        #expect(ScheduleMerge.mergingLiveUpdate(cached: cached, incoming: wrongLeague) == nil)
    }

    @Test func pureMergeFillsOnlyMissingCachedMetadata() {
        // Cached copy lacking logos, a home name and broadcasts is enriched, never downgraded.
        let cached = Game(
            id: Self.eventID, league: collegeFootball, startDate: Self.start, name: "", shortName: "",
            status: GameStatus(state: .live, shortDetail: "Q3", detail: "Q3 5:00"),
            away: competitor(
                Self.mtsuID, name: "MTSU", score: "10", isHome: false, leagueID: collegeFootball.id),
            home: competitor(
                Self.auburnID, name: "", score: "24", isHome: true, leagueID: collegeFootball.id),
            broadcasts: [])
        let incoming = Game(
            id: Self.eventID, league: collegeFootball, startDate: Self.start, name: "MTSU at Auburn",
            shortName: "MTSU @ AUB", status: GameStatus(state: .live, shortDetail: "Q3", detail: "Q3 4:59"),
            away: swappedSparseUpdate().home, home: swappedSparseUpdate().away, broadcasts: discoveryBroadcasts)
        let merged = ScheduleMerge.mergingLiveUpdate(cached: cached, incoming: incoming)
        #expect(merged?.name == "MTSU at Auburn")
        #expect(merged?.home.displayName == "Auburn Tigers")
        #expect(merged?.away.displayName == "MTSU")
        #expect(merged?.broadcasts == discoveryBroadcasts)
        #expect(merged?.home.score == "24" && merged?.away.score == "10")
        #expect(merged?.status.detail == "Q3 4:59")
    }
}
