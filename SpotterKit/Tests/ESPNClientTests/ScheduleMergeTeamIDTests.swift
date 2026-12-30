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

    // MARK: #05 reconciliation

    @Test func emptyOrWhitespaceIncomingScoreKeepsCachedScoreWhileClockAdopts() {
        let cached = discoveryGame()
        // Carried #04 advisory: an empty/invalid-string score is missing data, not a 0 or an erasure.
        let sparse = swappedSparseUpdate(auburnScore: "", mtsuScore: "  ", detail: "Q3 4:45")
        let merged = ScheduleMerge.mergingPoll(cached: [cached], polled: [sparse])
        let game = merged.first { $0.id == Self.eventID }
        #expect(game?.home.score == "24" && game?.away.score == "10")
        #expect(game?.status.detail == "Q3 4:45")
        // Per-side: an empty home score keeps the cached home score while a valid away score adopts.
        let mixed = swappedSparseUpdate(auburnScore: "", mtsuScore: "17", detail: "Q3 4:40")
        let mixedGame = ScheduleMerge.mergingPoll(cached: [cached], polled: [mixed]).first { $0.id == Self.eventID }
        #expect(mixedGame?.home.score == "24")
        #expect(mixedGame?.away.score == "17")
        #expect(mixedGame?.status.detail == "Q3 4:40")
    }

    @Test func pollWithCoverageSurfacesUncoveredPolledIDs() {
        let cached = discoveryGame()
        let valid = ScheduleMerge.mergingPollWithCoverage(cached: [cached], polled: [swappedSparseUpdate()])
        #expect(valid.coveredIDs == [Self.eventID])
        #expect(valid.uncoveredIDs.isEmpty)
        #expect(valid.games.first { $0.id == Self.eventID }?.home.score == "24")

        var wrongTeam = swappedSparseUpdate()
        wrongTeam = Game(
            id: wrongTeam.id, league: wrongTeam.league, startDate: wrongTeam.startDate, name: wrongTeam.name,
            shortName: wrongTeam.shortName, status: wrongTeam.status, away: wrongTeam.away,
            home: competitor("9999", name: "Other Team", score: "3", isHome: true, leagueID: collegeFootball.id),
            broadcasts: [])
        let wrong = ScheduleMerge.mergingPollWithCoverage(cached: [cached], polled: [wrongTeam])
        #expect(wrong.uncoveredIDs == [Self.eventID])
        #expect(wrong.coveredIDs.isEmpty)
        #expect(wrong.games == [cached])

        var unknown = swappedSparseUpdate()
        unknown = Game(
            id: unknown.id, league: unknown.league, startDate: unknown.startDate, name: unknown.name,
            shortName: unknown.shortName,
            status: GameStatus(state: .unknown, shortDetail: "", detail: ""),
            away: unknown.away, home: unknown.home, broadcasts: [])
        let unknownResult = ScheduleMerge.mergingPollWithCoverage(cached: [cached], polled: [unknown])
        #expect(unknownResult.uncoveredIDs == [Self.eventID])
        #expect(unknownResult.games == [cached])

        // A genuinely new id appends and counts as covered (accepted into the store).
        var appended = swappedSparseUpdate()
        appended = Game(
            id: "401920803", league: appended.league, startDate: appended.startDate, name: appended.name,
            shortName: appended.shortName, status: appended.status, away: appended.away,
            home: appended.home, broadcasts: [])
        let fresh = ScheduleMerge.mergingPollWithCoverage(cached: [cached], polled: [appended])
        #expect(fresh.coveredIDs == ["401920803"])
        #expect(fresh.uncoveredIDs.isEmpty)
        #expect(fresh.games.count == 2)
    }

    private var reconciliationNow: Date { Self.start.addingTimeInterval(1800) }

    /// Discovery copy for the same fixture: later detail, a changed broadcast list and a moved
    /// start date, so tests can tell which fields came from discovery vs accepted play.
    private func discoveryCopy(state: GameState = .live, auburnScore: String = "21", mtsuScore: String = "10") -> Game {
        Game(
            id: Self.eventID, league: collegeFootball, startDate: Self.start.addingTimeInterval(3600),
            name: "Discovery Name", shortName: "DISC",
            status: GameStatus(state: state, shortDetail: "Q3", detail: "Q3 4:00"),
            away: competitor(
                Self.mtsuID, name: "MTSU", score: mtsuScore, isHome: false, leagueID: collegeFootball.id),
            home: competitor(
                Self.auburnID, name: "Auburn", score: auburnScore, isHome: true, leagueID: collegeFootball.id),
            broadcasts: [
                Broadcast(
                    name: "Discovery Net", shortName: "DN", callLetters: nil, slug: "dn", medium: .tv,
                    isNational: true, priority: 1)
            ])
    }

    @Test func discoveryKeepsTargetedAcceptedPlayWhenDiscoveryStartedEarlier() {
        let accepted = discoveryGame()  // Auburn 24 – MTSU 10, Q3 5:00, rich broadcasts.
        let merged = ScheduleMerge.mergingDiscovery(
            cached: [accepted],
            result: ScheduleFetchResult(games: [discoveryCopy()], failedQueries: [], attemptedQueryCount: 1),
            now: reconciliationNow,
            targetedAccepted: [Self.eventID: accepted], targetedAcceptedAfterGeneration: [Self.eventID: 5],
            discoveryGeneration: 3)
        let game = merged.first { $0.id == Self.eventID }
        // Play preserved from the accepted targeted update...
        #expect(game?.home.score == "24" && game?.away.score == "10")
        #expect(game?.status.detail == "Q3 5:00")
        // ...while discovery metadata (name, broadcasts, start date) still applies.
        #expect(game?.name == "Discovery Name")
        #expect(game?.broadcasts.first?.name == "Discovery Net")
        #expect(game?.startDate == Self.start.addingTimeInterval(3600))
    }

    @Test func discoveryAppliesCorrectionWhenItStartedAfterTargetedAcceptance() {
        let accepted = discoveryGame()
        let merged = ScheduleMerge.mergingDiscovery(
            cached: [accepted],
            result: ScheduleFetchResult(games: [discoveryCopy()], failedQueries: [], attemptedQueryCount: 1),
            now: reconciliationNow,
            targetedAccepted: [Self.eventID: accepted], targetedAcceptedAfterGeneration: [Self.eventID: 5],
            discoveryGeneration: 6)
        let game = merged.first { $0.id == Self.eventID }
        // A later-started discovery is the authoritative correction path: reduced Auburn score applies.
        #expect(game?.home.score == "21" && game?.away.score == "10")
        #expect(game?.status.detail == "Q3 4:00")
    }

    @Test func discoveryFinalProgressesOverTargetedLiveAcceptance() {
        let accepted = discoveryGame()
        let merged = ScheduleMerge.mergingDiscovery(
            cached: [accepted],
            result: ScheduleFetchResult(
                games: [discoveryCopy(state: .final)], failedQueries: [], attemptedQueryCount: 1),
            now: reconciliationNow,
            targetedAccepted: [Self.eventID: accepted], targetedAcceptedAfterGeneration: [Self.eventID: 5],
            discoveryGeneration: 3)
        let game = merged.first { $0.id == Self.eventID }
        #expect(game?.status.state == .final)
        #expect(game?.home.score == "21")
    }

    @Test func discoveryKeepsConfirmedFinalPlayButAdoptsMetadata() {
        let cachedFinal = discoveryGame(state: .final, detail: "Final")
        let merged = ScheduleMerge.mergingDiscovery(
            cached: [cachedFinal],
            result: ScheduleFetchResult(games: [discoveryCopy()], failedQueries: [], attemptedQueryCount: 1),
            now: reconciliationNow)
        let game = merged.first { $0.id == Self.eventID }
        #expect(game?.status.state == .final)
        #expect(game?.home.score == "24" && game?.away.score == "10")
        #expect(game?.name == "Discovery Name")
        #expect(game?.broadcasts.first?.name == "Discovery Net")
    }

    @Test func successfulDiscoveryOmissionRetainsCoveredActiveGameWithinBounds() {
        let accepted = discoveryGame()
        let empty = ScheduleFetchResult(games: [], failedQueries: [], attemptedQueryCount: 1)
        // Covered (targeted-accepted) and still live within validity: retained through omission.
        let retained = ScheduleMerge.mergingDiscovery(
            cached: [accepted], result: empty, now: reconciliationNow,
            targetedAccepted: [Self.eventID: accepted], targetedAcceptedAfterGeneration: [Self.eventID: 5],
            discoveryGeneration: 6)
        #expect(retained == [accepted])
        // Pending targeted coverage (poll in flight, nothing accepted yet) also retains.
        let pendingRetained = ScheduleMerge.mergingDiscovery(
            cached: [accepted], result: empty, now: reconciliationNow,
            discoveryGeneration: 6, pendingTargetedIDs: [Self.eventID])
        #expect(pendingRetained == [accepted])
        // Expired live window (football ceiling 6 h from start): genuine expiry drops it.
        let expired = ScheduleMerge.mergingDiscovery(
            cached: [accepted], result: empty, now: Self.start.addingTimeInterval(7 * 3600),
            targetedAccepted: [Self.eventID: accepted], targetedAcceptedAfterGeneration: [Self.eventID: 5],
            discoveryGeneration: 6)
        #expect(expired.isEmpty)
        // No coverage at all: a successful omission is a genuine removal.
        let uncovered = ScheduleMerge.mergingDiscovery(
            cached: [accepted], result: empty, now: reconciliationNow, discoveryGeneration: 6)
        #expect(uncovered.isEmpty)
        // A final game is outside the retention window even when covered.
        let cachedFinal = discoveryGame(state: .final, detail: "Final")
        let finalDropped = ScheduleMerge.mergingDiscovery(
            cached: [cachedFinal], result: empty, now: reconciliationNow,
            targetedAccepted: [Self.eventID: cachedFinal], targetedAcceptedAfterGeneration: [Self.eventID: 5],
            discoveryGeneration: 6)
        #expect(finalDropped.isEmpty)
    }

    /// Verifier blocker regression: accepted play carried on an older-started (here equal-
    /// generation) live discovery copy. `mergingLiveUpdate` rejects the live→scheduled
    /// regression, so the carry must happen explicitly: accepted scheduled play (status + nil
    /// scores) survives, discovery identity/metadata (start date, name, broadcasts) applies.
    @Test func discoveryCarriesAcceptedScheduledPlayOnLiveDiscoveryMetadata() {
        let accepted = discoveryGame(state: .scheduled, detail: "Saturday 7:00 PM")
        let merged = ScheduleMerge.mergingDiscovery(
            cached: [accepted],
            result: ScheduleFetchResult(games: [discoveryCopy()], failedQueries: [], attemptedQueryCount: 1),
            now: reconciliationNow,
            targetedAccepted: [Self.eventID: accepted], targetedAcceptedAfterGeneration: [Self.eventID: 5],
            discoveryGeneration: 5)  // Equality boundary: acceptedAfter == discoveryGeneration protects.
        let game = merged.first { $0.id == Self.eventID }
        #expect(game?.status.state == .scheduled)
        #expect(game?.status.detail == "Saturday 7:00 PM")
        #expect(game?.home.score == nil && game?.away.score == nil)  // Discovery live scores must not leak.
        #expect(game?.name == "Discovery Name")
        #expect(game?.broadcasts.first?.name == "Discovery Net")
        #expect(game?.startDate == Self.start.addingTimeInterval(3600))
        #expect(game?.home.key == accepted.home.key && game?.away.key == accepted.away.key)
    }

    /// Advisory 2: a newer accepted final keeps its play (and discovery metadata) over an
    /// older-started discovery final with a different score; finals are outside the retention
    /// window, so generation protection must not depend on it.
    @Test func discoveryKeepsNewerAcceptedFinalScoreOverOlderDiscoveryFinal() {
        let accepted = discoveryGame(state: .final, detail: "Final")  // Auburn 24
        let merged = ScheduleMerge.mergingDiscovery(
            cached: [accepted],
            result: ScheduleFetchResult(
                games: [discoveryCopy(state: .final)], failedQueries: [], attemptedQueryCount: 1),
            now: reconciliationNow,
            targetedAccepted: [Self.eventID: accepted], targetedAcceptedAfterGeneration: [Self.eventID: 5],
            discoveryGeneration: 3)
        let game = merged.first { $0.id == Self.eventID }
        #expect(game?.status.state == .final)
        #expect(game?.home.score == "24" && game?.away.score == "10")
        #expect(game?.status.detail == "Final")
        #expect(game?.name == "Discovery Name")
    }

    /// Documented sub-case: when accepted and discovery genuinely describe different fixtures
    /// (team keys mismatch), the accepted play cannot be carried onto the discovery identity,
    /// so discovery wholesale wins.
    @Test func discoveryWinsWholesaleWhenAcceptedTeamsMismatchDiscovery() {
        let accepted = discoveryGame()
        var wrong = discoveryCopy()
        wrong = Game(
            id: wrong.id, league: wrong.league, startDate: wrong.startDate, name: wrong.name,
            shortName: wrong.shortName, status: wrong.status, away: wrong.away,
            home: competitor("9999", name: "Other Team", score: "21", isHome: true, leagueID: collegeFootball.id),
            broadcasts: wrong.broadcasts)
        let merged = ScheduleMerge.mergingDiscovery(
            cached: [accepted],
            result: ScheduleFetchResult(games: [wrong], failedQueries: [], attemptedQueryCount: 1),
            now: reconciliationNow,
            targetedAccepted: [Self.eventID: accepted], targetedAcceptedAfterGeneration: [Self.eventID: 5],
            discoveryGeneration: 3)
        #expect(merged.first { $0.id == Self.eventID } == wrong)
    }

    /// Advisory 3: non-numeric junk scores are missing data, not scores to adopt; valid
    /// numeric (and decimal) forms still adopt.
    @Test func nonNumericIncomingScoreKeepsCachedWhileNumericAndDecimalAdopt() {
        let cached = discoveryGame()
        let junk = swappedSparseUpdate(auburnScore: "N/A", mtsuScore: "abc", detail: "Q3 4:45")
        let junkGame = ScheduleMerge.mergingPoll(cached: [cached], polled: [junk]).first { $0.id == Self.eventID }
        #expect(junkGame?.home.score == "24" && junkGame?.away.score == "10")
        #expect(junkGame?.status.detail == "Q3 4:45")
        let numeric = swappedSparseUpdate(auburnScore: "21.5", mtsuScore: "17", detail: "Q3 4:40")
        let numericGame = ScheduleMerge.mergingPoll(cached: [cached], polled: [numeric]).first { $0.id == Self.eventID }
        #expect(numericGame?.home.score == "21.5" && numericGame?.away.score == "17")
    }

    // MARK: #07 carried #05 pins

    /// Score-form table (#07): junk forms are missing data — cached score kept, clock adopts;
    /// plain integer and decimal forms adopt.
    @Test func scoreFormTablePinsRejectedAndAdoptedForms() {
        let cached = discoveryGame()
        for rejected in ["-", ".", "+3", "1.2.3", "3a"] {
            let merged = ScheduleMerge.mergingPoll(
                cached: [cached],
                polled: [swappedSparseUpdate(auburnScore: rejected, mtsuScore: "17", detail: "Q3 4:45")]
            ).first { $0.id == Self.eventID }
            #expect(merged?.home.score == "24", "rejected form \(rejected) keeps cached home score")
            #expect(merged?.away.score == "17", "valid away score adopts beside rejected \(rejected)")
            #expect(merged?.status.detail == "Q3 4:45", "clock still adopts beside rejected \(rejected)")
        }
        for adopted in ["17", "21.5"] {
            let merged = ScheduleMerge.mergingPoll(
                cached: [cached],
                polled: [swappedSparseUpdate(auburnScore: adopted, mtsuScore: "10", detail: "Q3 4:40")]
            ).first { $0.id == Self.eventID }
            #expect(merged?.home.score == adopted, "adopted form \(adopted)")
        }
    }

    private func scheduledGame(start: Date) -> Game {
        Game(
            id: Self.eventID, league: collegeFootball, startDate: start,
            name: "MTSU at Auburn", shortName: "MTSU @ AUB",
            status: GameStatus(state: .scheduled, shortDetail: "Sat", detail: "Saturday 7:00 PM"),
            away: competitor(
                Self.mtsuID, name: "MTSU", score: nil, isHome: false, leagueID: collegeFootball.id),
            home: competitor(
                Self.auburnID, name: "Auburn", score: nil, isHome: true, leagueID: collegeFootball.id),
            broadcasts: discoveryBroadcasts)
    }

    /// Retention boundaries (#07, pure merge seam): a covered scheduled game is retained through
    /// successful broad omission inside the −6 h…+15 min poll window (both boundaries inclusive)
    /// and dropped outside it; an `.unknown`-state covered game is never retained.
    @Test func scheduledRetentionBoundariesPinPollWindow() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let empty = ScheduleFetchResult(games: [], failedQueries: [], attemptedQueryCount: 1)
        func retained(_ game: Game) -> [Game] {
            ScheduleMerge.mergingDiscovery(
                cached: [game], result: empty, now: now,
                targetedAccepted: [Self.eventID: game], targetedAcceptedAfterGeneration: [Self.eventID: 5],
                discoveryGeneration: 6)
        }
        #expect(retained(scheduledGame(start: now.addingTimeInterval(-3600))) == [scheduledGame(start: now.addingTimeInterval(-3600))])
        #expect(retained(scheduledGame(start: now.addingTimeInterval(600))).count == 1)
        // Both boundaries are inclusive.
        #expect(retained(scheduledGame(start: now.addingTimeInterval(-6 * 3600))).count == 1)
        #expect(retained(scheduledGame(start: now.addingTimeInterval(15 * 60))).count == 1)
        // One second outside either boundary drops the game.
        #expect(retained(scheduledGame(start: now.addingTimeInterval(-6 * 3600 - 1))).isEmpty)
        #expect(retained(scheduledGame(start: now.addingTimeInterval(15 * 60 + 1))).isEmpty)
        // Unknown state is outside the retention window even when covered.
        let unknown = discoveryGame(state: .unknown, detail: "")
        #expect(retained(unknown).isEmpty)
    }

    /// Empty-teamID rule (#07 decision): identity is the competitor key set. When both sides'
    /// key sets match exactly (distinct keys), an empty teamID still identifies its slot by
    /// elimination, so the live merge maps by key and the discovery carry preserves accepted
    /// play. A one-sided empty teamID changes the key set and stays uncovered (existing pins).
    @Test func emptyTeamIDWithMatchingKeySetsMergesAndCarries() {
        let cachedLive = Game(
            id: Self.eventID, league: collegeFootball, startDate: Self.start,
            name: "MTSU at Auburn", shortName: "MTSU @ AUB",
            status: GameStatus(state: .live, shortDetail: "Q3", detail: "Q3 5:00"),
            away: competitor("", name: "MTSU", score: "10", isHome: false, leagueID: collegeFootball.id),
            home: competitor(
                Self.auburnID, name: "Auburn", score: "24", isHome: true, leagueID: collegeFootball.id),
            broadcasts: discoveryBroadcasts)
        let swapped = Game(
            id: Self.eventID, league: collegeFootball, startDate: Self.start,
            name: "Auburn at MTSU", shortName: "AUB @ MTSU",
            status: GameStatus(state: .live, shortDetail: "Q3", detail: "Q3 4:59"),
            away: competitor(
                Self.auburnID, name: "Auburn", score: "24", isHome: false, leagueID: collegeFootball.id),
            home: competitor("", name: "MTSU", score: "17", isHome: true, leagueID: collegeFootball.id),
            broadcasts: [])
        let merged = ScheduleMerge.mergingLiveUpdate(cached: cachedLive, incoming: swapped)
        #expect(merged?.away.score == "17")
        #expect(merged?.home.score == "24")
        #expect(merged?.status.detail == "Q3 4:59")

        // Carry: accepted scheduled play (empty away teamID both sides) survives an older-started
        // live discovery copy on discovery metadata, instead of losing it wholesale.
        let accepted = Game(
            id: Self.eventID, league: collegeFootball, startDate: Self.start,
            name: "MTSU at Auburn", shortName: "MTSU @ AUB",
            status: GameStatus(state: .scheduled, shortDetail: "Sat", detail: "Saturday 7:00 PM"),
            away: competitor("", name: "MTSU", score: nil, isHome: false, leagueID: collegeFootball.id),
            home: competitor(
                Self.auburnID, name: "Auburn", score: nil, isHome: true, leagueID: collegeFootball.id),
            broadcasts: discoveryBroadcasts)
        var liveDiscovery = discoveryCopy()
        liveDiscovery = Game(
            id: liveDiscovery.id, league: liveDiscovery.league, startDate: liveDiscovery.startDate,
            name: liveDiscovery.name, shortName: liveDiscovery.shortName, status: liveDiscovery.status,
            away: competitor("", name: "MTSU", score: "10", isHome: false, leagueID: collegeFootball.id),
            home: liveDiscovery.home, broadcasts: liveDiscovery.broadcasts)
        let carried = ScheduleMerge.mergingDiscovery(
            cached: [accepted],
            result: ScheduleFetchResult(games: [liveDiscovery], failedQueries: [], attemptedQueryCount: 1),
            now: reconciliationNow,
            targetedAccepted: [Self.eventID: accepted], targetedAcceptedAfterGeneration: [Self.eventID: 5],
            discoveryGeneration: 5)
        let game = carried.first { $0.id == Self.eventID }
        #expect(game?.status.state == .scheduled)
        #expect(game?.home.score == nil && game?.away.score == nil)
        #expect(game?.name == "Discovery Name")
    }

    // MARK: #09 per-sport clock/pregame cases at the merge seam

    private func rolloutGame(
        league: League, state: GameState, detail: String,
        awayScore: String?, homeScore: String?, awayName: String = "Away", homeName: String = "Home",
        broadcasts: [Broadcast] = [], logos: Bool = false, id: String? = nil
    ) -> Game {
        Game(
            id: id ?? Self.eventID, league: league, startDate: Self.start,
            name: "\(awayName) at \(homeName)", shortName: "AWY @ HOM",
            status: GameStatus(state: state, shortDetail: detail, detail: detail),
            away: competitor(
                "11", name: awayName, score: awayScore, isHome: false, leagueID: league.id,
                logo: logos ? "https://example.invalid/away.png" : nil),
            home: competitor(
                "22", name: homeName, score: homeScore, isHome: true, leagueID: league.id,
                logo: logos ? "https://example.invalid/home.png" : nil),
            broadcasts: broadcasts)
    }

    /// #09: clock/display-only changes through the site scoreboard (football quarter,
    /// hockey period → intermission → OT, baseball inning/outs) adopt the new display
    /// fields while scores, team-ID identity and discovery metadata survive the merge.
    /// Synthetic games built in-test (no recorded samples invented as real).
    @Test func rolloutClockOnlyChangesAdoptDisplayFieldsAndKeepScoresPerSport() {
        struct Case {
            var league: League
            var cachedDetail: String
            var incomingDetail: String
            var awayScore: String
            var homeScore: String
        }
        func league(_ sport: Sport, _ slug: String, _ name: String) -> League {
            League(id: "\(sport.rawValue)/\(slug)", sport: sport, slug: slug, name: name, abbreviation: name)
        }
        let cases: [Case] = [
            Case(league: league(.basketball, "nba", "NBA"), cachedDetail: "Q3 5:00", incomingDetail: "Q3 4:30", awayScore: "90", homeScore: "84"),
            Case(league: league(.basketball, "wnba", "WNBA"), cachedDetail: "Q2 1:00", incomingDetail: "Q2 0:45", awayScore: "61", homeScore: "58"),
            Case(league: league(.basketball, "womens-college-basketball", "NCAAW"), cachedDetail: "Q4 2:00", incomingDetail: "Q4 1:58", awayScore: "70", homeScore: "69"),
            Case(league: league(.football, "nfl", "NFL"), cachedDetail: "Q2 0:00", incomingDetail: "Q3 12:00", awayScore: "14", homeScore: "10"),
            Case(league: league(.hockey, "nhl", "NHL"), cachedDetail: "2nd Period", incomingDetail: "2nd Intermission", awayScore: "2", homeScore: "1"),
            Case(league: league(.hockey, "nhl", "NHL"), cachedDetail: "3rd Period", incomingDetail: "OT 5:00", awayScore: "2", homeScore: "2"),
            Case(league: league(.baseball, "mlb", "MLB"), cachedDetail: "Bot 5th, 1 out", incomingDetail: "Bot 5th, 2 outs", awayScore: "3", homeScore: "2"),
            // #09 verifier completion: remaining eligible slugs (wnba above plus these).
            Case(league: league(.football, "college-football", "NCAAF"), cachedDetail: "Q1 5:00", incomingDetail: "Q1 4:30", awayScore: "7", homeScore: "3"),
            Case(league: league(.basketball, "mens-college-basketball", "NCAAM"), cachedDetail: "Q1 7:12", incomingDetail: "Q1 7:11", awayScore: "30", homeScore: "33"),
            Case(league: league(.hockey, "womens-college-hockey", "NCAAWH"), cachedDetail: "2nd Period", incomingDetail: "3rd Period", awayScore: "1", homeScore: "2"),
            Case(league: league(.hockey, "mens-college-hockey", "NCAAMH"), cachedDetail: "1st Period", incomingDetail: "1st Intermission", awayScore: "2", homeScore: "1"),
        ]
        for entry in cases {
            let cached = rolloutGame(
                league: entry.league, state: .live, detail: entry.cachedDetail,
                awayScore: entry.awayScore, homeScore: entry.homeScore,
                broadcasts: discoveryBroadcasts, logos: true)
            let incoming = rolloutGame(
                league: entry.league, state: .live, detail: entry.incomingDetail,
                awayScore: entry.awayScore, homeScore: entry.homeScore)
            let merged = ScheduleMerge.mergingLiveUpdate(cached: cached, incoming: incoming)
            #expect(merged != nil, "\(entry.league.slug) clock-only update accepted")
            #expect(merged?.status.detail == entry.incomingDetail, "\(entry.league.slug) display adopted")
            #expect(merged?.away.score == entry.awayScore && merged?.home.score == entry.homeScore, "\(entry.league.slug) scores kept")
            #expect(merged?.away.key == cached.away.key && merged?.home.key == cached.home.key, "\(entry.league.slug) team IDs")
            #expect(merged?.broadcasts == cached.broadcasts, "\(entry.league.slug) broadcasts survive")
            #expect(merged?.home.logoURL == cached.home.logoURL, "\(entry.league.slug) logos survive")
            #expect(merged?.league == cached.league, "\(entry.league.slug) league survives")
        }
    }

    /// #09 pregame suppression per enabled sport (#04 rule): a scheduled site scoreboard's
    /// 0–0 must not be adopted as a started score; the game stays scheduled with no scores.
    @Test func rolloutPregameZeroZeroIsNotAdoptedUnderMergedScheduledState() {
        func league(_ sport: Sport, _ slug: String, _ name: String) -> League {
            League(id: "\(sport.rawValue)/\(slug)", sport: sport, slug: slug, name: name, abbreviation: name)
        }
        for entry in [
            // All ten eligible slugs (#09 verifier completion: last six added).
            league(.football, "college-football", "NCAAF"),
            league(.football, "nfl", "NFL"),
            league(.basketball, "nba", "NBA"),
            league(.basketball, "wnba", "WNBA"),
            league(.basketball, "mens-college-basketball", "NCAAM"),
            league(.basketball, "womens-college-basketball", "NCAAW"),
            league(.hockey, "nhl", "NHL"),
            league(.hockey, "mens-college-hockey", "NCAAMH"),
            league(.hockey, "womens-college-hockey", "NCAAWH"),
            league(.baseball, "mlb", "MLB"),
        ] {
            let cached = rolloutGame(
                league: entry, state: .scheduled, detail: "Saturday 7:00 PM",
                awayScore: nil, homeScore: nil, broadcasts: discoveryBroadcasts)
            let incoming = rolloutGame(
                league: entry, state: .scheduled, detail: "Saturday 7:30 PM",
                awayScore: "0", homeScore: "0")
            let merged = ScheduleMerge.mergingPoll(cached: [cached], polled: [incoming])
                .first { $0.id == Self.eventID }
            #expect(merged?.status.state == .scheduled, "\(entry.slug) stays scheduled")
            #expect(merged?.away.score == nil && merged?.home.score == nil, "\(entry.slug) 0-0 suppressed")
            #expect(merged?.status.detail == "Saturday 7:30 PM", "\(entry.slug) detail adopted")
            #expect(merged?.broadcasts == cached.broadcasts, "\(entry.slug) metadata survives")
        }
    }

    @Test func wholesaleDiscoveryCorrectionsStillApplyWithoutTargetedCoverage() {
        // Reduced final score (final -> corrected final).
        let cachedFinal = discoveryGame(state: .final, detail: "Final")
        let correctedFinal = ScheduleMerge.mergingPartialResult(
            cached: [cachedFinal],
            result: ScheduleFetchResult(
                games: [discoveryCopy(state: .final)], failedQueries: [], attemptedQueryCount: 1))
        #expect(correctedFinal.first { $0.id == Self.eventID }?.status.state == .final)
        #expect(correctedFinal.first { $0.id == Self.eventID }?.home.score == "21")
        // Rescheduling / postponement (scheduled -> scheduled, moved date) and
        // cancellation (scheduled -> final) replace wholesale.
        let scheduled = discoveryGame(state: .scheduled, detail: "Saturday 7:00 PM")
        let moved = ScheduleMerge.mergingPartialResult(
            cached: [scheduled],
            result: ScheduleFetchResult(games: [discoveryCopy()], failedQueries: [], attemptedQueryCount: 1))
        #expect(moved.first { $0.id == Self.eventID }?.startDate == Self.start.addingTimeInterval(3600))
        let cancelled = ScheduleMerge.mergingPartialResult(
            cached: [scheduled],
            result: ScheduleFetchResult(
                games: [discoveryCopy(state: .final)], failedQueries: [], attemptedQueryCount: 1))
        #expect(cancelled.first { $0.id == Self.eventID }?.status.state == .final)
    }

    // MARK: #10 soccer clocks, corrections and shootouts at the merge seam

    private var eplLeague: League {
        League(id: "soccer/eng.1", sport: .soccer, slug: "eng.1", name: "Premier League", abbreviation: "EPL")
    }

    /// #10 Colombia pattern (merge seam, synthetic in-test games): a halftime discovery copy
    /// vs a site 86' copy at the same score — the clock-only advance is accepted and
    /// adopted by team ID, scores/team identity/broadcasts survive. Stoppage-time clocks
    /// (`90+3'`, `45+2'`) adopt as opaque display strings: minute strings are never
    /// compared and full time is never inferred from elapsed wall time (an `in` payload
    /// at `90+3'` stays live, however long the match has run).
    @Test func soccerClockOnlyAdvanceAndStoppageTimeAdoptWithoutInferringFinal() {
        let halftime = rolloutGame(
            league: eplLeague, state: .live, detail: "45'",
            awayScore: "1", homeScore: "1", broadcasts: discoveryBroadcasts, logos: true)
        let eightySix = rolloutGame(
            league: eplLeague, state: .live, detail: "86'",
            awayScore: "1", homeScore: "1")
        let merged = ScheduleMerge.mergingLiveUpdate(cached: halftime, incoming: eightySix)
        #expect(merged != nil, "same-score clock advance is valid covered play")
        #expect(merged?.status.detail == "86'" && merged?.status.shortDetail == "86'")
        #expect(merged?.away.score == "1" && merged?.home.score == "1")
        #expect(merged?.away.key == halftime.away.key && merged?.home.key == halftime.home.key)
        #expect(merged?.broadcasts == halftime.broadcasts)
        #expect(merged?.home.logoURL == halftime.home.logoURL)

        for stoppage in ["45+2'", "90+3'"] {
            let incoming = rolloutGame(
                league: eplLeague, state: .live, detail: stoppage, awayScore: "1", homeScore: "1")
            let stoppageMerged = ScheduleMerge.mergingLiveUpdate(cached: halftime, incoming: incoming)
            #expect(stoppageMerged?.status.state == .live, "\(stoppage) stays live; FT never inferred")
            #expect(stoppageMerged?.status.detail == stoppage)
        }
    }

    /// #10: a real break (halftime) with a stationary clock is valid unchanged data — it
    /// merges to a no-op identical game and counts as covered (coverage resets downstream),
    /// never as a failure. A site FT then progresses over it before any header copy.
    @Test func soccerHalftimeStationaryClockIsValidUnchangedAndFTProgresses() {
        let halftime = rolloutGame(
            league: eplLeague, state: .live, detail: "45'",
            awayScore: "0", homeScore: "0", broadcasts: discoveryBroadcasts)
        let unchanged = rolloutGame(
            league: eplLeague, state: .live, detail: "45'",
            awayScore: "0", homeScore: "0")
        #expect(ScheduleMerge.mergingLiveUpdate(cached: halftime, incoming: unchanged) == halftime)
        let coverage = ScheduleMerge.mergingPollWithCoverage(cached: [halftime], polled: [unchanged])
        #expect(coverage.coveredIDs == [Self.eventID] && coverage.uncoveredIDs.isEmpty)

        let ft = rolloutGame(league: eplLeague, state: .final, detail: "FT", awayScore: "2", homeScore: "0")
        let progressed = ScheduleMerge.mergingPoll(cached: [halftime], polled: [ft]).first { $0.id == Self.eventID }
        #expect(progressed?.status.state == .final && progressed?.status.detail == "FT")
        #expect(progressed?.away.score == "2" && progressed?.home.score == "0")
        #expect(progressed?.broadcasts == halftime.broadcasts)
    }

    /// #10: a legitimate downward correction (2 to 1) at 86' on the same team IDs is
    /// adopted by team ID — corrections are never rejected as regressions.
    @Test func soccerDownwardScoreCorrectionByTeamIDIsAdopted() {
        let cached = rolloutGame(
            league: eplLeague, state: .live, detail: "86'", awayScore: "2", homeScore: "0",
            broadcasts: discoveryBroadcasts)
        let corrected = rolloutGame(
            league: eplLeague, state: .live, detail: "86'", awayScore: "1", homeScore: "0")
        let merged = ScheduleMerge.mergingPoll(cached: [cached], polled: [corrected]).first { $0.id == Self.eventID }
        #expect(merged?.away.score == "1" && merged?.home.score == "0")
        #expect(merged?.away.key == cached.away.key && merged?.home.key == cached.home.key)
        #expect(merged?.broadcasts == cached.broadcasts)
    }

    /// #10: postponement arrives as an unmodelled state string, which the decoder maps to
    /// `.unknown`; at the merge seam such a copy is uncovered — the cached game is left
    /// untouched (never adopted as live play, never a coverage reset).
    @Test func soccerPostponedUnknownCopyIsUncovered() {
        let cached = rolloutGame(
            league: eplLeague, state: .live, detail: "86'", awayScore: "1", homeScore: "1")
        let postponed = rolloutGame(
            league: eplLeague, state: .unknown, detail: "Postponed", awayScore: "1", homeScore: "1")
        #expect(ScheduleMerge.mergingLiveUpdate(cached: cached, incoming: postponed) == nil)
        let result = ScheduleMerge.mergingPollWithCoverage(cached: [cached], polled: [postponed])
        #expect(result.uncoveredIDs == [Self.eventID] && result.coveredIDs.isEmpty)
        #expect(result.games == [cached])
    }

    /// #10 shootouts (merge seam; synthetic games, IDs are the ticket's): extra-time
    /// 1-1 live play progresses to FT-Pens final. The normalized `post`/`FT-Pens` status
    /// and detail are preserved verbatim, regulation goals stay 1-1 — no fabricated draw
    /// winner is synthesized and no shootout tally is summed into the scores (the model
    /// has no shootout fields; see the #10 odd doc representation limit). Broadcasts
    /// survive, exactly as for any site-scoreboard final.
    @Test func soccerFTPensFinalPreservesRegulationScoreAndDetail() {
        let copaLeague = League(id: "soccer/esp.copa_del_rey", sport: .soccer, slug: "esp.copa_del_rey", name: "Copa del Rey", abbreviation: "ESP")
        for (eventID, awayName, homeName) in [
            ("401938072", "Cartagena", "Sevilla"),
            ("401938087", "Antequera", "Villarreal"),
        ] {
            let extraTime = rolloutGame(
                league: copaLeague, state: .live, detail: "120'",
                awayScore: "1", homeScore: "1", awayName: awayName, homeName: homeName,
                broadcasts: discoveryBroadcasts, id: eventID)
            let pens = rolloutGame(
                league: copaLeague, state: .final, detail: "FT-Pens",
                awayScore: "1", homeScore: "1", awayName: awayName, homeName: homeName, id: eventID)
            let merged = ScheduleMerge.mergingPoll(cached: [extraTime], polled: [pens]).first { $0.id == eventID }
            #expect(merged?.status.state == .final, "\(eventID) FT-Pens is final")
            #expect(merged?.status.shortDetail == "FT-Pens" && merged?.status.detail == "FT-Pens", "\(eventID) detail preserved")
            #expect(merged?.away.score == "1" && merged?.home.score == "1", "\(eventID) regulation goals only, never goals+tallies")
            #expect(merged?.away.key == extraTime.away.key && merged?.home.key == extraTime.home.key, "\(eventID) team IDs")
            #expect(merged?.broadcasts == extraTime.broadcasts, "\(eventID) broadcasts survive")
        }
    }

    /// #10 Bradford terminal pin (merge seam): once a confirmed FT is accepted, a stale
    /// live copy (39' 0-2) arriving afterwards cannot revive it — the final play and
    /// detail win in `mergingPoll` (the #05 final protection), whichever feed delivered it.
    @Test func soccerStaleLiveCopyAfterFinalCannotReviveLivePlay() {
        let cachedFT = rolloutGame(
            league: eplLeague, state: .final, detail: "FT", awayScore: "5", homeScore: "0",
            awayName: "Manchester City", homeName: "Bradford", broadcasts: discoveryBroadcasts,
            id: "401932185")
        let staleLive = rolloutGame(
            league: eplLeague, state: .live, detail: "39'", awayScore: "2", homeScore: "0",
            awayName: "Manchester City", homeName: "Bradford", id: "401932185")
        let merged = ScheduleMerge.mergingPoll(cached: [cachedFT], polled: [staleLive]).first { $0.id == "401932185" }
        #expect(merged?.status.state == .final && merged?.status.detail == "FT")
        #expect(merged?.away.score == "5" && merged?.home.score == "0")
        #expect(merged?.broadcasts == cachedFT.broadcasts)
    }

    // MARK: #16 soccer rollout merge pins (Athena #06 sweep fixtures)

    /// #16 fra.coupe_de_france shootout (recorded sweep capture 2026-12-18, minimized
    /// fixture `scoreboard-soccer-fra-coupe-pens.json` — not synthetic): the live
    /// shootout-phase event 401937562 decodes live `Pens` 1–1 and the final event
    /// 401937597 decodes final `FT-Pens` 2–2 with regulation scores preserved. Merging
    /// the final over a live Pens copy of the same fixture teams keeps regulation
    /// goals (never goals+tally sums), team IDs and cached broadcasts.
    @Test func fraCoupePensSweepFinalPreservesRegulationScoreThroughMerge() throws {
        let decoded = try ESPNScoreboardDecoder.decode(loadFixture("scoreboard-soccer-fra-coupe-pens"), sport: .soccer)
        let livePens = try #require(decoded.first { $0.id == "401937562" })
        #expect(livePens.status.state == .live && livePens.status.shortDetail == "Pens" && livePens.status.detail == "Penalties")
        #expect(livePens.home.key.teamID == "7730" && livePens.away.key.teamID == "21306")
        #expect(livePens.home.score == "1" && livePens.away.score == "1")
        let finalPens = try #require(decoded.first { $0.id == "401937597" })
        #expect(finalPens.status.state == .final && finalPens.status.shortDetail == "FT-Pens" && finalPens.status.detail == "FT-Pens")
        #expect(finalPens.home.key.teamID == "3243" && finalPens.away.key.teamID == "9009")
        #expect(finalPens.home.score == "2" && finalPens.away.score == "2", "regulation goals only")
        let liveCopy = Game(
            id: finalPens.id, league: finalPens.league, startDate: finalPens.startDate,
            name: finalPens.name, shortName: finalPens.shortName,
            status: GameStatus(state: .live, shortDetail: "Pens", detail: "Penalties"),
            away: finalPens.away, home: finalPens.home, broadcasts: discoveryBroadcasts)
        let merged = ScheduleMerge.mergingPoll(cached: [liveCopy], polled: [finalPens]).first { $0.id == "401937597" }
        #expect(merged?.status.state == .final && merged?.status.shortDetail == "FT-Pens")
        #expect(merged?.home.score == "2" && merged?.away.score == "2")
        #expect(merged?.home.key.teamID == "3243" && merged?.away.key.teamID == "9009")
        #expect(merged?.broadcasts == discoveryBroadcasts)
    }

    /// #16 crc.1 postponed (recorded sweep capture 2026-12-18, minimized fixture
    /// `scoreboard-soccer-crc-postponed.json`): `STATUS_POSTPONED` arrives as
    /// `post`/`Postponed` and decodes `.final` — current semantics are terminal-final
    /// (merges accept, per Athena #06 hazard 4), NOT the `#10` unmodelled
    /// `postponed`-state-string → `.unknown` uncovering (that pin stands above). A
    /// scheduled cached copy merges to the postponed final (covered), and a stale
    /// live copy afterwards cannot revive it.
    @Test func crcPostponedSweepEventIsTerminalFinalThroughMerge() throws {
        let decoded = try ESPNScoreboardDecoder.decode(loadFixture("scoreboard-soccer-crc-postponed"), sport: .soccer)
        let postponed = try #require(decoded.first { $0.id == "401915248" })
        #expect(postponed.status.state == .final && postponed.status.shortDetail == "Postponed" && postponed.status.detail == "Postponed")
        #expect(postponed.home.key.teamID == "20705" && postponed.away.key.teamID == "2057")
        #expect(postponed.home.score == "0" && postponed.away.score == "0")
        let crcLeague = League(id: "soccer/crc.1", sport: .soccer, slug: "crc.1", name: "Costa Rican Primera Division", abbreviation: "CRC")
        let scheduled = rolloutGame(
            league: crcLeague, state: .scheduled, detail: "Sat 9:00 PM",
            awayScore: nil, homeScore: nil, broadcasts: discoveryBroadcasts, id: "401915248")
        // Same fixture teams/scores as the decoded postponed event, at the merge seam.
        let incoming = rolloutGame(
            league: crcLeague, state: .final, detail: "Postponed",
            awayScore: "0", homeScore: "0", id: "401915248")
        // rolloutGame uses stand-in team IDs 11/22; align the incoming copy with the
        // scheduled copy (merge identity is team IDs) — the decoded fixture pin above
        // already proved the real IDs 2057/20705 decode correctly.
        let coverage = ScheduleMerge.mergingPollWithCoverage(cached: [scheduled], polled: [incoming])
        #expect(coverage.coveredIDs == ["401915248"] && coverage.uncoveredIDs.isEmpty)
        let merged = coverage.games.first { $0.id == "401915248" }
        #expect(merged?.status.state == .final && merged?.status.detail == "Postponed")
        #expect(merged?.broadcasts == scheduled.broadcasts)
        let staleLive = rolloutGame(
            league: crcLeague, state: .live, detail: "45'",
            awayScore: "0", homeScore: "0", id: "401915248")
        let revived = ScheduleMerge.mergingPoll(cached: coverage.games, polled: [staleLive]).first { $0.id == "401915248" }
        #expect(revived?.status.state == .final && revived?.status.detail == "Postponed", "postponed final is terminal")
    }

    /// #16 newly-enabled-slug merge pattern (synthetic in-test games, `ger.1`): clock-only
    /// advance on a newly enabled soccer slug adopts the new clock by team ID while
    /// scores, identity, logos and discovery broadcasts survive — the #10 eng.1 pattern
    /// generalized to a #16 slug.
    @Test func newlyEnabledGer1ClockOnlyAdvancePreservesBroadcasts() {
        let gerLeague = League(id: "soccer/ger.1", sport: .soccer, slug: "ger.1", name: "German Bundesliga", abbreviation: "GER")
        let halftime = rolloutGame(
            league: gerLeague, state: .live, detail: "45'",
            awayScore: "1", homeScore: "1", broadcasts: discoveryBroadcasts, logos: true)
        let eightySix = rolloutGame(
            league: gerLeague, state: .live, detail: "86'",
            awayScore: "1", homeScore: "1")
        let merged = ScheduleMerge.mergingLiveUpdate(cached: halftime, incoming: eightySix)
        #expect(merged != nil, "clock-only advance covered for ger.1")
        #expect(merged?.status.detail == "86'" && merged?.status.state == .live)
        #expect(merged?.away.score == "1" && merged?.home.score == "1")
        #expect(merged?.away.key == halftime.away.key && merged?.home.key == halftime.home.key)
        #expect(merged?.broadcasts == halftime.broadcasts)
        #expect(merged?.home.logoURL == halftime.home.logoURL)
        #expect(merged?.league.slug == "ger.1")
    }
}
