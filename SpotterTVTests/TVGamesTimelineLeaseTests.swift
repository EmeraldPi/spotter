import Foundation
import SpotterFeed
import SpotterModels
import Testing
@testable import SpotterTV

/// The tvOS Games screen's polling demand, as a pure function of the feed it builds and an explicit `now`.
/// `TimelineView(.everyMinute)` itself cannot be driven in a unit test, so these drive the static decision the
/// view feeds to `liveScoreLease` — the same seam the iOS `GamesPollDemandTests` use for `GamesView`.
@MainActor @Suite struct TVGamesTimelineLeaseTests {
    /// 2026-11-21 12:00 UTC, an explicit fixture instant.
    private let kickoff = Date(timeIntervalSince1970: 1_795_262_400)

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    private func game(
        _ id: String = "g", sport: Sport = .basketball, state: GameState, start: Date
    ) -> Game {
        let league = League(id: "\(sport.rawValue)/x", sport: sport, slug: "x", name: "X", abbreviation: "X")
        func side(_ abbr: String, home: Bool) -> Competitor {
            Competitor(
                key: TeamKey(leagueID: league.id, teamID: "\(id)\(abbr)"), displayName: abbr, shortName: abbr,
                abbreviation: abbr, location: nil, colorHex: nil, alternateColorHex: nil, logoURL: nil,
                logoDarkURL: nil, score: nil, isHome: home)
        }
        return Game(
            id: id, league: league, startDate: start, name: "A at H", shortName: "A@H",
            status: GameStatus(state: state, shortDetail: "", detail: ""),
            away: side("A", home: false), home: side("H", home: true), broadcasts: [])
    }

    private func feed(
        games: [Game], day: ScheduleDay = .today, filter: FeedFilter = FeedFilter(), now: Date
    ) -> HomeFeed {
        HomeFeedBuilder.build(
            games: games, day: day, filter: filter, preferences: Preferences(), now: now, calendar: calendar)
    }

    private func visibleIDs(_ feed: HomeFeed) -> [String] {
        (feed.featured + feed.rows.flatMap(\.games)).map(\.id)
    }

    @MainActor
    private final class LeaseRecorder {
        private(set) var history: [Bool] = []
        func record(_ visible: Bool) { history.append(visible) }
    }

    @Test func sixteenMinutesBeforeKickoffNeedsNoLease() {
        let g = game(state: .scheduled, start: kickoff)
        let now = kickoff.addingTimeInterval(-16 * 60)
        let feed = feed(games: [g], now: now)
        // The game is visible (Featured/row), so the idle verdict is the time window, not invisibility.
        #expect(visibleIDs(feed).contains(g.id))
        #expect(!TVGamesView.needsPolling(feed: feed, now: now))
    }

    @Test func fifteenMinutesBeforeKickoffAndKickoffNeedALease() {
        let g = game(state: .scheduled, start: kickoff)
        for now in [kickoff.addingTimeInterval(-15 * 60), kickoff] {
            let feed = feed(games: [g], now: now)
            #expect(visibleIDs(feed).contains(g.id))
            #expect(TVGamesView.needsPolling(feed: feed, now: now))
        }
    }

    @Test func liveToFinalReleasesTheLeaseWhenNoEligibleGameRemains() {
        let now = kickoff.addingTimeInterval(3600)
        let liveFeed = feed(games: [game(state: .live, start: kickoff)], now: now)
        #expect(visibleIDs(liveFeed).contains("g"))
        #expect(TVGamesView.needsPolling(feed: liveFeed, now: now))

        let finalFeed = feed(games: [game(state: .final, start: kickoff)], now: now)
        // The final card stays on screen; only the polling demand goes away.
        #expect(visibleIDs(finalFeed).contains("g"))
        #expect(!TVGamesView.needsPolling(feed: finalFeed, now: now))
    }

    @Test func idleScheduledExpiryCrossingReleasesTheLease() {
        // Still scheduled (ESPN never flipped it): demand follows the −6 h scheduled bound.
        let g = game(state: .scheduled, start: kickoff)
        let before = kickoff.addingTimeInterval(5 * 3600 + 59 * 60)
        let beforeFeed = feed(games: [g], now: before)
        #expect(visibleIDs(beforeFeed).contains(g.id))
        #expect(TVGamesView.needsPolling(feed: beforeFeed, now: before))

        let after = kickoff.addingTimeInterval(6 * 3600 + 1)
        let afterFeed = feed(games: [g], now: after)
        #expect(visibleIDs(afterFeed).contains(g.id))
        #expect(!TVGamesView.needsPolling(feed: afterFeed, now: after))
    }

    @Test func idleLiveExpiryCrossingReleasesTheLease() {
        // Soccer's live ceiling is 4 h from kickoff; at the cutoff the row is no longer believed live.
        let g = game(sport: .soccer, state: .live, start: kickoff)
        let before = kickoff.addingTimeInterval(4 * 3600 - 1)
        let beforeFeed = feed(games: [g], now: before)
        #expect(visibleIDs(beforeFeed).contains(g.id))
        #expect(TVGamesView.needsPolling(feed: beforeFeed, now: before))

        let atCutoff = kickoff.addingTimeInterval(4 * 3600)
        let cutoffFeed = feed(games: [g], now: atCutoff)
        #expect(visibleIDs(cutoffFeed).contains(g.id))
        #expect(!TVGamesView.needsPolling(feed: cutoffFeed, now: atCutoff))
    }

    @Test func tomorrowGameInvisibleOnTodayDoesNotCreateDemand() {
        // Kickoff five minutes after midnight, seen from 23:50 the night before: inside the 15-minute window,
        // but on Tomorrow's day — invisible while Today is selected.
        let tomorrowKickoff = kickoff.addingTimeInterval(12 * 3600 + 5 * 60)
        let now = tomorrowKickoff.addingTimeInterval(-15 * 60)
        let g = game(state: .scheduled, start: tomorrowKickoff)

        let todayFeed = feed(games: [g], day: .today, now: now)
        #expect(!visibleIDs(todayFeed).contains(g.id))
        #expect(!TVGamesView.needsPolling(feed: todayFeed, now: now))

        // Control: the same instant on the Tomorrow feed is visible and needs polling.
        let tomorrowFeed = feed(games: [g], day: .tomorrow, now: now)
        #expect(visibleIDs(tomorrowFeed).contains(g.id))
        #expect(TVGamesView.needsPolling(feed: tomorrowFeed, now: now))
    }

    @Test func sportFilteredOutGameDoesNotCreateDemand() {
        let g = game(state: .scheduled, start: kickoff)
        let now = kickoff.addingTimeInterval(-15 * 60)

        let filtered = feed(games: [g], filter: FeedFilter(sport: .soccer), now: now)
        #expect(!visibleIDs(filtered).contains(g.id))
        #expect(!TVGamesView.needsPolling(feed: filtered, now: now))

        // Control: unfiltered, the same game is visible and needs polling.
        let unfiltered = feed(games: [g], now: now)
        #expect(visibleIDs(unfiltered).contains(g.id))
        #expect(TVGamesView.needsPolling(feed: unfiltered, now: now))
    }

    @Test func liveOnlyFilteredOutGameDoesNotCreateDemand() {
        let g = game(state: .scheduled, start: kickoff)
        let now = kickoff.addingTimeInterval(-15 * 60)

        let filtered = feed(games: [g], filter: FeedFilter(liveOnly: true), now: now)
        #expect(!visibleIDs(filtered).contains(g.id))
        #expect(!TVGamesView.needsPolling(feed: filtered, now: now))
    }

    @Test func liveOnlyStaleLiveGameStillCreatesPollingDemand() {
        // Presentation under Live-only hides the stale game entirely; the lease demand feed (built
        // stale-agnostic, as TVGamesView does) must still see the raw-live game or recovery polling stops.
        let now = kickoff.addingTimeInterval(3600)
        let g = game(state: .live, start: kickoff)
        let presentation = HomeFeedBuilder.build(
            games: [g], day: .today, filter: FeedFilter(liveOnly: true), preferences: Preferences(), now: now,
            calendar: calendar, staleLiveGameIDs: [g.id])
        #expect(!visibleIDs(presentation).contains(g.id))
        #expect(TVGamesView.needsPolling(feed: presentation, now: now))
    }

    @Test func leaseFollowsTheTimelineDecisionAcrossKickoffAndFinal() {
        let recorder = LeaseRecorder()
        let lease = ScreenLiveLease(owner: UUID()) { visible, _ in recorder.record(visible) }

        func update(games: [Game], now: Date) {
            lease.update(
                needsPolling: TVGamesView.needsPolling(feed: feed(games: games, now: now), now: now),
                isPresented: true, isForeground: true)
        }

        update(games: [game(state: .scheduled, start: kickoff)], now: kickoff.addingTimeInterval(-16 * 60))
        #expect(recorder.history.isEmpty)  // no lease yet: still outside the window
        update(games: [game(state: .scheduled, start: kickoff)], now: kickoff.addingTimeInterval(-15 * 60))
        update(games: [game(state: .live, start: kickoff)], now: kickoff.addingTimeInterval(3600))
        #expect(recorder.history == [true])
        update(games: [game(state: .final, start: kickoff)], now: kickoff.addingTimeInterval(3600))
        #expect(recorder.history == [true, false])
    }

    // MARK: Hero refresh targets (#11) from the same feed TVGamesView renders

    private func heroFeed(
        games: [Game], preferences: Preferences = Preferences(), stale: Set<String> = [], now: Date
    ) -> HomeFeed {
        HomeFeedBuilder.build(
            games: games, day: .today, filter: FeedFilter(), preferences: preferences, now: now,
            calendar: calendar, staleLiveGameIDs: stale)
    }

    @Test func heroTargetsAppearAtKickoffMinuteRebuild() {
        let g = game(state: .scheduled, start: kickoff)
        let before = feed(games: [g], now: kickoff.addingTimeInterval(-16 * 60))
        #expect(visibleIDs(before).contains("g"))
        #expect(before.heroTargetIDs.isEmpty)
        let atKickoff = feed(games: [g], now: kickoff)
        #expect(atKickoff.heroTargetIDs == ["g"])
    }

    @Test func delayedFavoriteInHiddenLeagueIsHeroTargetWithoutRow() {
        let now = kickoff.addingTimeInterval(3600)
        let g = game(state: .live, start: kickoff)
        let favorite = FavoriteTeam(
            key: TeamKey(leagueID: g.league.id, teamID: "gH"), displayName: "H", abbreviation: "H")
        let prefs = Preferences(favoriteTeams: [favorite], hiddenLeagueIDs: [g.league.id])
        let feed = heroFeed(games: [g], preferences: prefs, stale: ["g"], now: now)
        #expect(feed.featured.map(\.id) == ["g"])
        #expect(feed.rows.isEmpty)
        #expect(feed.heroTargetIDs == ["g"])
        #expect(TVGamesView.needsPolling(feed: feed, now: now))
    }

    @Test func liveOnlyDelayedHasNoHeroTargetButKeepsLeaseDemand() {
        let now = kickoff.addingTimeInterval(3600)
        let g = game(state: .live, start: kickoff)
        let presentation = HomeFeedBuilder.build(
            games: [g], day: .today, filter: FeedFilter(liveOnly: true), preferences: Preferences(), now: now,
            calendar: calendar, staleLiveGameIDs: ["g"])
        #expect(presentation.heroTargetIDs.isEmpty)
        #expect(TVGamesView.needsPolling(feed: presentation, now: now))
    }

    @Test func finalRemovesHeroTargetAndLeaseDemand() {
        let now = kickoff.addingTimeInterval(3600)
        let liveFeed = feed(games: [game(state: .live, start: kickoff)], now: now)
        #expect(liveFeed.heroTargetIDs == ["g"])
        #expect(TVGamesView.needsPolling(feed: liveFeed, now: now))
        let finalFeed = feed(games: [game(state: .final, start: kickoff)], now: now)
        #expect(finalFeed.heroTargetIDs.isEmpty)
        #expect(!TVGamesView.needsPolling(feed: finalFeed, now: now))
    }

    @Test func tennisAndMMAHeroesAreTargets() {
        let now = kickoff.addingTimeInterval(3600)
        let tennis = game("t", sport: .tennis, state: .live, start: kickoff)
        let mma = game("m", sport: .mma, state: .live, start: kickoff)
        let feed = feed(games: [tennis, mma], now: now)
        #expect(feed.heroTargetIDs == ["t", "m"])
    }
}
