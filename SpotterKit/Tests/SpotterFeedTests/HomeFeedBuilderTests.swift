import Foundation
import Testing
import SpotterModels
@testable import SpotterFeed

struct HomeFeedBuilderTests {
    func build(
        _ games: [Game], day: ScheduleDay = .today, filter: FeedFilter = FeedFilter(), prefs: Preferences = Preferences()
    ) -> HomeFeed {
        HomeFeedBuilder.build(games: games, day: day, filter: filter, preferences: prefs, now: now, calendar: nyCalendar)
    }

    @Test func lateLiveGameFromYesterdayIsToday() {
        let g = makeGame(id: "1", start: local(2026, 11, 16, 23, 30), state: .live)
        // 1:00 am local: 1.5 h into the game (basketball window is 5 h), so it is still validly live.
        let early = local(2026, 11, 17, 1, 0)
        #expect(HomeFeedBuilder.games([g], on: .today, now: early, calendar: nyCalendar).count == 1)
        #expect(HomeFeedBuilder.games([g], on: .tomorrow, now: early, calendar: nyCalendar).isEmpty)
    }

    @Test func gameAfterMidnightOfDayAfterTomorrowIsExcluded() {
        let late = makeGame(id: "1", start: local(2026, 11, 19, 0, 30))
        let ok = makeGame(id: "2", start: local(2026, 11, 18, 23, 59))
        let result = HomeFeedBuilder.games([late, ok], on: .tomorrow, now: now, calendar: nyCalendar)
        #expect(result.map(\.id) == ["2"])
    }

    @Test func featuredFavoritesFirstThenLiveCappedAtTen() {
        let lg = makeLeague("nba")
        let prefs = Preferences(favoriteTeams: [favorite(lg, "fav")])
        var games = (0..<12).map { makeGame(id: "L\($0)", league: lg, start: now.addingTimeInterval(Double($0)), state: .live) }
        games += (0..<3).map { makeGame(id: "F\($0)", league: lg, start: now.addingTimeInterval(3600 * Double($0 + 1)), home: "fav") }
        let feed = build(games, prefs: prefs)
        #expect(feed.featured.count == 10)
        #expect(feed.featured.map(\.id) == ["F0", "F1", "F2", "L0", "L1", "L2", "L3", "L4", "L5", "L6"])

        let few = [
            makeGame(id: "F2", league: lg, start: now.addingTimeInterval(7200), home: "fav"),
            makeGame(id: "F1", league: lg, start: now.addingTimeInterval(3600), home: "fav"),
            makeGame(id: "L1", league: lg, start: now, state: .live),
            makeGame(id: "L2", league: lg, start: now.addingTimeInterval(60), state: .live),
            makeGame(id: "F3", league: lg, start: now.addingTimeInterval(9000), home: "fav"),
            makeGame(id: "X", league: lg, start: now.addingTimeInterval(10), state: .final, home: "fav"),
        ]
        #expect(build(few, prefs: prefs).featured.map(\.id) == ["F1", "F2", "F3", "L1", "L2"])
    }

    @Test func liveFavoriteSortsBeforeEarlierLiveNonFavorite() {
        let lg = makeLeague("nba")
        let prefs = Preferences(favoriteTeams: [favorite(lg, "fav")])
        let games = [
            makeGame(id: "early", league: lg, start: now, state: .live),
            makeGame(id: "favLive", league: lg, start: now.addingTimeInterval(600), state: .live, home: "fav"),
        ]
        #expect(build(games, prefs: prefs).featured.map(\.id) == ["favLive", "early"])
    }

    @Test func favoriteInHiddenLeagueStillFeaturedButRowHidden() {
        let lg = makeLeague("nba")
        let g = makeGame(id: "1", league: lg, home: "fav")
        var prefs = Preferences(favoriteTeams: [favorite(lg, "fav")], hiddenLeagueIDs: [lg.id])
        let hidden = build([g], prefs: prefs)
        #expect(hidden.featured.map(\.id) == ["1"])
        #expect(hidden.rows.isEmpty)
        prefs.setHidden(false, leagueID: lg.id)
        #expect(build([g], prefs: prefs).rows.map(\.id) == [lg.id])
    }

    @Test func hiddenLeagueLiveWithoutFavoriteNotFeatured() {
        let lg = makeLeague("nba")
        let g = makeGame(id: "1", league: lg, state: .live)
        #expect(build([g], prefs: Preferences(hiddenLeagueIDs: [lg.id])).featured.isEmpty)
    }

    @Test func liveOnlyAndSportFiltersApplyToFeaturedAndRows() {
        let nba = makeLeague("nba")
        let nhl = makeLeague("nhl", sport: .hockey)
        let games = [
            makeGame(id: "1", league: nba, state: .live),
            makeGame(id: "2", league: nba),
            makeGame(id: "3", league: nhl, state: .live),
        ]
        let live = build(games, filter: FeedFilter(liveOnly: true))
        #expect(Set(live.rows.flatMap(\.games).map(\.id)) == ["1", "3"])
        let hockey = build(games, filter: FeedFilter(sport: .hockey))
        #expect(hockey.featured.map(\.id) == ["3"])
        #expect(hockey.rows.map(\.id) == [nhl.id])
        let both = build(games, filter: FeedFilter(liveOnly: true, sport: .basketball))
        #expect(both.featured.map(\.id) == ["1"])
        #expect(both.rows.flatMap(\.games).map(\.id) == ["1"])
    }

    @Test func rowsOrderedByLeagueOrderThenCountThenName() {
        let a = makeLeague("a", name: "Alpha")
        let b = makeLeague("b", name: "Beta")
        let c = makeLeague("c", name: "Charlie")
        let d = makeLeague("d", name: "Delta")
        let games = [
            makeGame(id: "1", league: a), makeGame(id: "2", league: b), makeGame(id: "3", league: b),
            makeGame(id: "4", league: c), makeGame(id: "5", league: d),
            makeGame(id: "6", league: d, start: now.addingTimeInterval(-60)),
        ]
        let feed = build(games, prefs: Preferences(leagueOrder: [c.id, a.id]))
        #expect(feed.rows.map(\.id) == [c.id, a.id, b.id, d.id])
        #expect(feed.rows.last?.games.map(\.id) == ["6", "5"])
        let none = build(games)
        #expect(none.rows.map(\.id) == [b.id, d.id, a.id, c.id])
    }

    @Test func leagueRowGamesSortFavoritesLiveUpcomingFinal() {
        let lg = makeLeague("nba")
        let prefs = Preferences(favoriteTeams: [favorite(lg, "fav")])
        let games = [
            makeGame(id: "finalFav", league: lg, start: now.addingTimeInterval(-3 * 3600), state: .final, home: "fav"),
            makeGame(id: "upcoming", league: lg, start: now.addingTimeInterval(600)),
            makeGame(id: "favUpcoming", league: lg, start: now.addingTimeInterval(7200), home: "fav"),
            makeGame(id: "liveOther", league: lg, start: now.addingTimeInterval(-3600), state: .live),
            makeGame(id: "finalOther", league: lg, start: now.addingTimeInterval(-4 * 3600), state: .final),
            makeGame(id: "favLive", league: lg, start: now.addingTimeInterval(-600), state: .live, away: "fav"),
        ]
        let feed = build(games, prefs: prefs)
        #expect(feed.rows.first?.games.map(\.id) == ["favLive", "favUpcoming", "liveOther", "upcoming", "finalOther", "finalFav"])
    }

    func frozenSoccer(id: String, start: Date) -> Game {
        let base = makeGame(id: id, league: makeLeague("eng.1", sport: .soccer), start: start, state: .live)
        return Game(
            id: base.id, league: base.league, startDate: base.startDate, name: base.name, shortName: base.shortName,
            status: GameStatus(state: .live, shortDetail: "PEN", detail: "Penalties"),
            away: scored(base.away, "2"), home: scored(base.home, "2"), broadcasts: [])
    }

    func scored(_ c: Competitor, _ score: String) -> Competitor {
        Competitor(
            key: c.key, displayName: c.displayName, shortName: c.shortName, abbreviation: c.abbreviation,
            location: nil, colorHex: nil, alternateColorHex: nil, logoURL: nil, logoDarkURL: nil, score: score,
            isHome: c.isHome)
    }

    func build(_ games: [Game], filter: FeedFilter = FeedFilter(), at instant: Date) -> HomeFeed {
        HomeFeedBuilder.build(
            games: games, day: .today, filter: filter, preferences: Preferences(), now: instant, calendar: nyCalendar)
    }

    @Test func frozenPenaltiesExpiresAtBoundary() {
        let ghost = frozenSoccer(id: "ghost", start: local(2026, 11, 16, 22, 30))
        let cutoff = local(2026, 11, 17, 2, 30)
        let justBefore = cutoff.addingTimeInterval(-1)

        #expect(HomeFeedBuilder.games([ghost], on: .today, now: justBefore, calendar: nyCalendar).map(\.id) == ["ghost"])
        #expect(build([ghost], filter: FeedFilter(liveOnly: true), at: justBefore).rows.flatMap(\.games).map(\.id) == ["ghost"])
        #expect(build([ghost], at: justBefore).featured.map(\.id) == ["ghost"])

        #expect(HomeFeedBuilder.games([ghost], on: .today, now: cutoff, calendar: nyCalendar).isEmpty)
        #expect(build([ghost], filter: FeedFilter(liveOnly: true), at: cutoff).rows.isEmpty)
        #expect(build([ghost], at: cutoff).featured.isEmpty)

        // Same-day expired: still in Today's league row with its scores, but neither live-only nor Featured.
        let sameDay = frozenSoccer(id: "sameDay", start: local(2026, 11, 17, 0, 30))
        let feed = build([sameDay], at: now)
        #expect(feed.rows.flatMap(\.games).map(\.id) == ["sameDay"])
        #expect(feed.rows.first?.games.first?.home.score == "2")
        #expect(feed.featured.isEmpty)
        #expect(build([sameDay], filter: FeedFilter(liveOnly: true), at: now).rows.isEmpty)
    }

    // MARK: Featured = live + starting soon (window 30 min either side of kickoff)

    @Test func soonWindowBoundariesAreInclusiveAtThirtyMinutes() {
        let lg = makeLeague("nba")
        func featured(offset: TimeInterval) -> Bool {
            let g = makeGame(id: "g", league: lg, start: now.addingTimeInterval(offset))
            return build([g]).featured.map(\.id) == ["g"]
        }
        #expect(featured(offset: 30 * 60))
        #expect(!featured(offset: 30 * 60 + 1))
        #expect(featured(offset: -30 * 60))
        #expect(!featured(offset: -30 * 60 - 1))
        #expect(featured(offset: 0))
    }

    @Test func featuredOrdersFavoritesFirstLiveFavoritesFirst() {
        let lg = makeLeague("nba")
        let prefs = Preferences(favoriteTeams: [favorite(lg, "fav")])
        let games = [
            makeGame(id: "laterFav", league: lg, start: now.addingTimeInterval(2 * 3600), home: "fav"),
            makeGame(id: "soonOther", league: lg, start: now.addingTimeInterval(5 * 60)),
            makeGame(id: "soonFav", league: lg, start: now.addingTimeInterval(20 * 60), home: "fav"),
            makeGame(id: "liveOther", league: lg, start: now.addingTimeInterval(-3600), state: .live),
            makeGame(id: "liveFav", league: lg, start: now.addingTimeInterval(-1800), state: .live, home: "fav"),
            makeGame(id: "farOther", league: lg, start: now.addingTimeInterval(3 * 3600)),
        ]
        #expect(
            build(games, prefs: prefs).featured.map(\.id)
                == ["liveFav", "soonFav", "laterFav", "liveOther", "soonOther"])
    }

    @Test func soonGamesInHiddenLeaguesAreExcludedUnlessAFavoriteIsInvolved() {
        let lg = makeLeague("nba")
        let prefs = Preferences(favoriteTeams: [favorite(lg, "fav")], hiddenLeagueIDs: [lg.id])
        let games = [
            makeGame(id: "other", league: lg, start: now.addingTimeInterval(60)),
            makeGame(id: "fav", league: lg, start: now.addingTimeInterval(60), home: "fav"),
        ]
        #expect(build(games, prefs: prefs).featured.map(\.id) == ["fav"])
    }

    @Test func soonGamesCountAgainstTheFeaturedLimitOfTen() {
        let lg = makeLeague("nba")
        let games = (0..<14).map { makeGame(id: "S\($0)", league: lg, start: now.addingTimeInterval(Double($0) * 60)) }
        let ids = build(games).featured.map(\.id)
        #expect(ids.count == 10)
        #expect(ids == (0..<10).map { "S\($0)" })
    }

    @Test func expiredRawLiveGameIsNotFeaturedAsSoon() {
        // Raw state live but past the basketball window (5 h): neither live nor scheduled, so it is not featured.
        let g = makeGame(id: "ghost", league: makeLeague("nba"), start: now.addingTimeInterval(-6 * 3600), state: .live)
        #expect(build([g]).featured.isEmpty)
    }

    @Test func finalGameInsideTheSoonWindowIsNotFeatured() {
        let g = makeGame(id: "done", league: makeLeague("nba"), start: now.addingTimeInterval(-10 * 60), state: .final)
        #expect(build([g]).featured.isEmpty)
    }

    // MARK: Stale live treatment (T5) — last score kept, live priority/badge lost, card reachable

    func liveScored(id: String, league: League, start: Date, home: String = "h", awayScore: String = "1", homeScore: String = "0") -> Game {
        let base = makeGame(id: id, league: league, start: start, state: .live, home: home)
        return Game(
            id: base.id, league: base.league, startDate: base.startDate, name: base.name, shortName: base.shortName,
            status: GameStatus(state: .live, shortDetail: "Q3", detail: "3rd Quarter"),
            away: scored(base.away, awayScore), home: scored(base.home, homeScore), broadcasts: [])
    }

    @Test func recoveryDemandHonorsFiltersFavoritesAndExpiry() {
        let nba = makeLeague("nba")
        let liveOnly = FeedFilter(liveOnly: true)
        let a = liveScored(id: "a", league: nba, start: now, home: "fav")
        let h = liveScored(id: "h", league: makeLeague("nhl", sport: .hockey), start: now)
        let hockey = buildStale([a, h], stale: ["a", "h"], filter: FeedFilter(liveOnly: true, sport: .hockey))
        #expect(hockey.isEmpty)
        #expect(hockey.pollingGames == [h])
        var hidden = Preferences()
        hidden.hiddenLeagueIDs = [nba.id]
        #expect(buildStale([a], stale: ["a"], filter: liveOnly, prefs: hidden).pollingGames.isEmpty)
        hidden.favoriteTeams = [favorite(nba, "fav")]
        #expect(buildStale([a], stale: ["a"], filter: liveOnly, prefs: hidden).pollingGames == [a])
        let expired = liveScored(id: "e", league: nba, start: now.addingTimeInterval(-21600))
        #expect(buildStale([expired], stale: ["e"], filter: liveOnly).pollingGames.isEmpty)
        #expect(buildStale([a], stale: ["a"]).pollingGames.contains(a))
    }

    func buildStale(_ games: [Game], stale: Set<String>, filter: FeedFilter = FeedFilter(), prefs: Preferences = Preferences()) -> HomeFeed {
        HomeFeedBuilder.build(games: games, day: .today, filter: filter, preferences: prefs, now: now, calendar: nyCalendar, staleLiveGameIDs: stale)
    }

    @Test func favoritesOnlyFilterKeepsFavoriteGamesInHeroAndRows() {
        let lg = makeLeague("nba")
        let prefs = Preferences(favoriteTeams: [favorite(lg, "fav")])
        let games = [
            makeGame(id: "favGame", league: lg, start: now.addingTimeInterval(3600), home: "fav"),
            makeGame(id: "otherGame", league: lg, start: now.addingTimeInterval(3600)),
            makeGame(id: "favLive", league: lg, start: now.addingTimeInterval(-600), state: .live, away: "fav"),
            makeGame(id: "otherLive", league: lg, start: now.addingTimeInterval(-600), state: .live),
        ]
        let favorites = build(games, filter: FeedFilter(favoritesOnly: true), prefs: prefs)
        #expect(favorites.rows.flatMap(\.games).map(\.id) == ["favLive", "favGame"])
        #expect(favorites.featured.map(\.id) == ["favLive", "favGame"])

        let hockey = makeLeague("nhl", sport: .hockey)
        let withSport = build(
            games + [makeGame(id: "favHockey", league: hockey, start: now.addingTimeInterval(3600), home: "fav")],
            filter: FeedFilter(sport: .basketball, favoritesOnly: true), prefs: prefs)
        #expect(withSport.rows.flatMap(\.games).map(\.id) == ["favLive", "favGame"])

        let liveFavorites = build(games, filter: FeedFilter(liveOnly: true, favoritesOnly: true), prefs: prefs)
        #expect(liveFavorites.rows.flatMap(\.games).map(\.id) == ["favLive"])
    }

    @Test func staleLiveLosesFeaturedPriorityButStaysInRowsWithScore() {
        let lg = makeLeague("nba")
        let staleGame = liveScored(id: "stale", league: lg, start: now.addingTimeInterval(-3600), awayScore: "2")
        let liveGame = liveScored(id: "live", league: lg, start: now.addingTimeInterval(-1800))
        let feed = buildStale([staleGame, liveGame], stale: ["stale"])
        #expect(feed.featured.map(\.id) == ["live"])
        #expect(feed.rows.flatMap(\.games).map(\.id).contains("stale"))
        #expect(feed.rows.flatMap(\.games).first { $0.id == "stale" }?.away.score == "2")
        #expect(feed.staleLiveGameIDs == ["stale"])
    }

    @Test func delayedFavoriteStillFeaturedAheadOfLiveOthers() {
        let lg = makeLeague("nba")
        let prefs = Preferences(favoriteTeams: [favorite(lg, "fav")])
        let staleFav = liveScored(id: "stale", league: lg, start: now.addingTimeInterval(-3600), home: "fav")
        let live = liveScored(id: "live", league: lg, start: now)
        let feed = buildStale([staleFav, live], stale: ["stale"], prefs: prefs)
        #expect(feed.featured.map(\.id) == ["stale", "live"])
        #expect(feed.rows.flatMap(\.games).map(\.id) == ["stale", "live"])
        var hidden = prefs
        hidden.hiddenLeagueIDs = [lg.id]
        let delayed = buildStale([staleFav], stale: ["stale"], prefs: hidden)
        #expect(delayed.rows.isEmpty)
        #expect(delayed.featured == [staleFav])
        #expect(buildStale([staleFav], stale: ["stale"], filter: FeedFilter(liveOnly: true), prefs: hidden).isEmpty)
    }

    @Test func staleLiveExcludedFromLiveOnlyFilter() {
        let lg = makeLeague("nba")
        let staleGame = liveScored(id: "stale", league: lg, start: now.addingTimeInterval(-3600))
        let liveGame = liveScored(id: "live", league: lg, start: now.addingTimeInterval(-1800))
        let feed = buildStale([staleGame, liveGame], stale: ["stale"], filter: FeedFilter(liveOnly: true))
        #expect(feed.rows.flatMap(\.games).map(\.id) == ["live"])
    }

    @Test func staleLiveFromYesterdayStillReachableInTodayRows() {
        let lg = makeLeague("nba")
        let g = liveScored(id: "late", league: lg, start: local(2026, 11, 16, 23, 30))
        let early = local(2026, 11, 17, 1, 0)
        let feed = HomeFeedBuilder.build(
            games: [g], day: .today, filter: FeedFilter(), preferences: Preferences(), now: early, calendar: nyCalendar, staleLiveGameIDs: ["late"])
        #expect(feed.rows.flatMap(\.games).map(\.id) == ["late"])
        #expect(feed.featured.isEmpty)
    }

    @Test func withoutStaleSetLiveGamesKeepFeaturedPriority() {
        let lg = makeLeague("nba")
        let g = liveScored(id: "live", league: lg, start: now.addingTimeInterval(-3600))
        #expect(build([g]).featured.map(\.id) == ["live"])
    }

    @Test func availableSportsIgnoresFilters() {
        let nba = makeLeague("nba")
        let nhl = makeLeague("nhl", sport: .hockey)
        let games = [makeGame(id: "1", league: nhl), makeGame(id: "2", league: nba)]
        let feed = build(games, filter: FeedFilter(liveOnly: true))
        #expect(feed.availableSports == [.basketball, .hockey])
        #expect(feed.isEmpty)
    }

    // MARK: Hero refresh targets (#11) — smallest Featured subset needing a score refresh at feedNow

    @Test func heroTargetsIncludeEligibleLiveAndDelayedFavorite() {
        let lg = makeLeague("nba")
        let prefs = Preferences(favoriteTeams: [favorite(lg, "fav")])
        let live = liveScored(id: "live", league: lg, start: now.addingTimeInterval(-3600))
        let delayed = liveScored(id: "delayed", league: lg, start: now.addingTimeInterval(-3600), home: "fav")
        let feed = buildStale([live, delayed], stale: ["delayed"], prefs: prefs)
        #expect(feed.featured.map(\.id) == ["delayed", "live"])
        #expect(feed.heroTargetIDs == ["live", "delayed"])
    }

    @Test func delayedNonFavoriteInRowsIsNotAHeroTarget() {
        let lg = makeLeague("nba")
        let staleRow = liveScored(id: "staleRow", league: lg, start: now.addingTimeInterval(-3600))
        let feed = buildStale([staleRow], stale: ["staleRow"])
        #expect(feed.featured.isEmpty)
        #expect(feed.rows.flatMap(\.games).map(\.id) == ["staleRow"])
        #expect(feed.heroTargetIDs.isEmpty)
    }

    @Test func delayedFavoriteInHiddenLeagueIsHeroTargetWithoutRow() {
        let lg = makeLeague("nba")
        let prefs = Preferences(favoriteTeams: [favorite(lg, "fav")], hiddenLeagueIDs: [lg.id])
        let delayed = liveScored(id: "delayed", league: lg, start: now.addingTimeInterval(-3600), home: "fav")
        let feed = buildStale([delayed], stale: ["delayed"], prefs: prefs)
        #expect(feed.featured.map(\.id) == ["delayed"])
        #expect(feed.rows.isEmpty)
        #expect(feed.heroTargetIDs == ["delayed"])
    }

    @Test func scheduledKickoffArrivedWithinSoonWindowIsHeroTarget() {
        let lg = makeLeague("nba")
        let arrived = makeGame(id: "arrived", league: lg, start: now.addingTimeInterval(-10 * 60))
        #expect(build([arrived]).featured.map(\.id) == ["arrived"])
        #expect(build([arrived]).heroTargetIDs == ["arrived"])
        let boundary = makeGame(id: "boundary", league: lg, start: now.addingTimeInterval(-30 * 60))
        #expect(build([boundary]).heroTargetIDs == ["boundary"])
        let prefs = Preferences(favoriteTeams: [favorite(lg, "fav")])
        let out = makeGame(id: "out", league: lg, start: now.addingTimeInterval(-30 * 60 - 1), home: "fav")
        let feed = build([out], prefs: prefs)
        #expect(feed.featured.map(\.id) == ["out"])
        #expect(feed.heroTargetIDs.isEmpty)
    }

    @Test func futureSoonScheduledIsFeaturedButNotHeroTargetUntilKickoff() {
        let lg = makeLeague("nba")
        let g = makeGame(id: "g", league: lg, start: now.addingTimeInterval(10 * 60))
        #expect(build([g]).featured.map(\.id) == ["g"])
        #expect(build([g]).heroTargetIDs.isEmpty)
        #expect(build([g], at: g.startDate.addingTimeInterval(-1)).heroTargetIDs.isEmpty)
        #expect(build([g], at: g.startDate).heroTargetIDs == ["g"])
    }

    @Test func finalHeroIsNotAHeroTarget() {
        let lg = makeLeague("nba")
        let prefs = Preferences(favoriteTeams: [favorite(lg, "fav")])
        let live = makeGame(id: "g", league: lg, start: now.addingTimeInterval(-3600), state: .live)
        #expect(build([live], prefs: prefs).heroTargetIDs == ["g"])
        let final = makeGame(id: "g", league: lg, start: now.addingTimeInterval(-3600), state: .final, home: "fav")
        let feed = build([final], prefs: prefs)
        #expect(feed.featured.isEmpty)
        #expect(feed.heroTargetIDs.isEmpty)
    }

    @Test func expiredLiveHeroIsNotAHeroTarget() {
        let soccer = makeLeague("eng.1", sport: .soccer)
        let prefs = Preferences(favoriteTeams: [favorite(soccer, "fav")])
        let expired = liveScored(id: "expired", league: soccer, start: now.addingTimeInterval(-4 * 3600), home: "fav")
        let feed = buildStale([expired], stale: ["expired"], prefs: prefs)
        #expect(feed.featured.isEmpty)
        #expect(feed.heroTargetIDs.isEmpty)
    }

    @Test func distantFutureFavoriteIsFeaturedButNotHeroTarget() {
        let lg = makeLeague("nba")
        let prefs = Preferences(favoriteTeams: [favorite(lg, "fav")])
        let g = makeGame(id: "later", league: lg, start: now.addingTimeInterval(2 * 3600), home: "fav")
        let feed = build([g], prefs: prefs)
        #expect(feed.featured.map(\.id) == ["later"])
        #expect(feed.heroTargetIDs.isEmpty)
    }

    @Test func hiddenLeagueLiveWithoutFavoriteIsNotHeroTarget() {
        let lg = makeLeague("nba")
        let g = makeGame(id: "hidden", league: lg, start: now.addingTimeInterval(-3600), state: .live)
        let feed = build([g], prefs: Preferences(hiddenLeagueIDs: [lg.id]))
        #expect(feed.featured.isEmpty)
        #expect(feed.heroTargetIDs.isEmpty)
    }

    @Test func liveOnlyHidesDelayedHeroTargetButKeepsRecoveryPollingGames() {
        let lg = makeLeague("nba")
        let prefs = Preferences(favoriteTeams: [favorite(lg, "fav")])
        let delayed = liveScored(id: "delayed", league: lg, start: now.addingTimeInterval(-3600), home: "fav")
        let feed = buildStale([delayed], stale: ["delayed"], filter: FeedFilter(liveOnly: true), prefs: prefs)
        #expect(feed.isEmpty)
        #expect(feed.heroTargetIDs.isEmpty)
        #expect(feed.pollingGames.map(\.id) == ["delayed"])
    }

    @Test func sportFilterRemovesHeroTarget() {
        let lg = makeLeague("nba")
        let live = makeGame(id: "live", league: lg, start: now.addingTimeInterval(-3600), state: .live)
        #expect(build([live]).heroTargetIDs == ["live"])
        let feed = build([live], filter: FeedFilter(sport: .hockey))
        #expect(feed.featured.isEmpty)
        #expect(feed.heroTargetIDs.isEmpty)
    }

    @Test func twoHeroesInSameLeagueAreBothHeroTargets() {
        let lg = makeLeague("nba")
        let games = [
            makeGame(id: "h1", league: lg, start: now.addingTimeInterval(-3600), state: .live),
            makeGame(id: "h2", league: lg, start: now.addingTimeInterval(-3540), state: .live),
        ]
        let feed = build(games)
        #expect(feed.featured.map(\.id) == ["h1", "h2"])
        #expect(feed.heroTargetIDs == ["h1", "h2"])
    }

    @Test func tennisAndMMAHeroesAreHeroTargets() {
        let tennis = makeLeague("wta", sport: .tennis)
        let mma = makeLeague("ufc", sport: .mma)
        let games = [
            makeGame(id: "t1", league: tennis, start: now.addingTimeInterval(-3600), state: .live),
            makeGame(id: "m1", league: mma, start: now.addingTimeInterval(-3600), state: .live),
        ]
        let feed = build(games)
        #expect(Set(feed.featured.map(\.id)) == ["t1", "m1"])
        #expect(feed.heroTargetIDs == ["t1", "m1"])
    }

    @Test func emptyFeedHasNoHeroTargets() {
        #expect(build([]).heroTargetIDs.isEmpty)
        #expect(HomeFeed.empty.heroTargetIDs.isEmpty)
    }

    @Test func heroTargetsAreCappedWithFeaturedAtTen() {
        let lg = makeLeague("nba")
        let games = (0..<12).map { makeGame(id: "L\($0)", league: lg, start: now.addingTimeInterval(Double($0)), state: .live) }
        let feed = build(games)
        #expect(feed.heroTargetIDs == Set(feed.featured.map(\.id)))
        #expect(feed.heroTargetIDs.count == 10)
        #expect(!feed.heroTargetIDs.contains("L10"))
        #expect(!feed.heroTargetIDs.contains("L11"))
    }
}
