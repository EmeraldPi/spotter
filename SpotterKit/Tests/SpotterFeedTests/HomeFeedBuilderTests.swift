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
        #expect(HomeFeedBuilder.games([g], on: .today, now: now, calendar: nyCalendar).count == 1)
        #expect(HomeFeedBuilder.games([g], on: .tomorrow, now: now, calendar: nyCalendar).isEmpty)
    }

    @Test func gameAfterMidnightOfDayAfterTomorrowIsExcluded() {
        let late = makeGame(id: "1", start: local(2026, 11, 19, 0, 30))
        let ok = makeGame(id: "2", start: local(2026, 11, 18, 23, 59))
        let result = HomeFeedBuilder.games([late, ok], on: .tomorrow, now: now, calendar: nyCalendar)
        #expect(result.map(\.id) == ["2"])
    }

    @Test func featuredLiveFirstThenFavoritesCappedAtTen() {
        let lg = makeLeague("nba")
        let prefs = Preferences(favoriteTeams: [favorite(lg, "fav")])
        var games = (0..<12).map { makeGame(id: "L\($0)", league: lg, start: now.addingTimeInterval(Double($0)), state: .live) }
        games += (0..<3).map { makeGame(id: "F\($0)", league: lg, start: now.addingTimeInterval(3600 * Double($0 + 1)), home: "fav") }
        let feed = build(games, prefs: prefs)
        #expect(feed.featured.count == 10)
        #expect(feed.featured.allSatisfy { $0.isLive })

        let few = [
            makeGame(id: "F2", league: lg, start: now.addingTimeInterval(7200), home: "fav"),
            makeGame(id: "F1", league: lg, start: now.addingTimeInterval(3600), home: "fav"),
            makeGame(id: "L1", league: lg, start: now, state: .live),
            makeGame(id: "L2", league: lg, start: now.addingTimeInterval(60), state: .live),
            makeGame(id: "F3", league: lg, start: now.addingTimeInterval(9000), home: "fav"),
            makeGame(id: "X", league: lg, start: now.addingTimeInterval(10), state: .final, home: "fav"),
        ]
        #expect(build(few, prefs: prefs).featured.map(\.id) == ["L1", "L2", "F1", "F2", "F3"])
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

    @Test func availableSportsIgnoresFilters() {
        let nba = makeLeague("nba")
        let nhl = makeLeague("nhl", sport: .hockey)
        let games = [makeGame(id: "1", league: nhl), makeGame(id: "2", league: nba)]
        let feed = build(games, filter: FeedFilter(liveOnly: true))
        #expect(feed.availableSports == [.basketball, .hockey])
        #expect(feed.isEmpty)
    }
}
