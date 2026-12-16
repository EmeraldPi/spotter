import Foundation
import SpotterFeed
import SpotterModels
import SwiftUI
import Testing
import UIKit
@testable import Spotter

/// What a Games screen asks the polling lease for, as a pure function of the visible games and an explicit `now`.
@MainActor @Suite struct GamesPollDemandTests {
    /// 2026-11-21 12:00 UTC, an explicit fixture instant.
    private let kickoff = Date(timeIntervalSince1970: 1_795_262_400)

    private func game(_ sport: Sport = .basketball, state: GameState, start: Date) -> Game {
        let league = League(id: "\(sport.rawValue)/x", sport: sport, slug: "x", name: "X", abbreviation: "X")
        func side(_ abbr: String, home: Bool) -> Competitor {
            Competitor(
                key: TeamKey(leagueID: league.id, teamID: abbr), displayName: abbr, shortName: abbr, abbreviation: abbr,
                location: nil, colorHex: nil, alternateColorHex: nil, logoURL: nil, logoDarkURL: nil, score: nil,
                isHome: home)
        }
        return Game(
            id: "g", league: league, startDate: start, name: "A at H", shortName: "A@H",
            status: GameStatus(state: state, shortDetail: "", detail: ""),
            away: side("A", home: false), home: side("H", home: true), broadcasts: [])
    }

    @Test func fourteenMinutesBeforeKickoffNeedsPolling() {
        let g = game(state: .scheduled, start: kickoff)
        #expect(ScheduleStore.needsPolling(in: [g], now: kickoff.addingTimeInterval(-14 * 60)))
    }

    @Test func sixteenMinutesBeforeKickoffDoesNotNeedPolling() {
        let g = game(state: .scheduled, start: kickoff)
        #expect(!ScheduleStore.needsPolling(in: [g], now: kickoff.addingTimeInterval(-16 * 60)))
    }

    @Test func crossingKickoffStartsPollingWithoutAnyOtherChange() {
        let g = game(state: .scheduled, start: kickoff)
        #expect(!ScheduleStore.needsPolling(in: [g], now: kickoff.addingTimeInterval(-16 * 60)))
        #expect(ScheduleStore.needsPolling(in: [g], now: kickoff.addingTimeInterval(-15 * 60)))
    }

    @Test func pastKickoffStillScheduledUnderSixHoursNeedsPolling() {
        let g = game(state: .scheduled, start: kickoff)
        #expect(ScheduleStore.needsPolling(in: [g], now: kickoff.addingTimeInterval(5 * 3600 + 59 * 60)))
    }

    @Test func finalGameNeverNeedsPolling() {
        let g = game(state: .final, start: kickoff)
        #expect(!ScheduleStore.needsPolling(in: [g], now: kickoff.addingTimeInterval(-60)))
        #expect(!ScheduleStore.needsPolling(in: [g], now: kickoff.addingTimeInterval(3600)))
    }

    @Test func expiredLiveGameDoesNotNeedPolling() {
        let g = game(.soccer, state: .live, start: kickoff)
        #expect(ScheduleStore.needsPolling(in: [g], now: kickoff.addingTimeInterval(4 * 3600 - 1)))
        #expect(!ScheduleStore.needsPolling(in: [g], now: kickoff.addingTimeInterval(4 * 3600)))
    }

    @Test func staleScheduledGameOlderThanSixHoursDoesNotNeedPolling() {
        let g = game(state: .scheduled, start: kickoff)
        #expect(!ScheduleStore.needsPolling(in: [g], now: kickoff.addingTimeInterval(6 * 3600 + 1)))
    }

    @Test func pollingIsWindowRelativeNotDayRelative() {
        // A game five minutes after midnight, visible on the Tomorrow feed, qualifies at 23:55: the rule is "kickoff
        // within 15 minutes of `now`", not "starts today".
        let g = game(state: .scheduled, start: kickoff)
        #expect(ScheduleStore.needsPolling(in: [g], now: kickoff.addingTimeInterval(-5 * 60)))
        #expect(!ScheduleStore.needsPolling(in: [g], now: kickoff.addingTimeInterval(-16 * 60)))
    }

    @Test func noGamesNeedNoPolling() {
        #expect(!ScheduleStore.needsPolling(in: [], now: kickoff))
    }

    @Test func backgroundingDropsTheLeaseForAKickoffDrivenScreen() async {
        let h = ScheduleLeaseHarness()
        let lease = ScreenLiveLease(owner: UUID()) { h.store.setLiveContentVisible($0, owner: $1) }
        let g = game(state: .scheduled, start: kickoff)
        let needs = ScheduleStore.needsPolling(in: [g], now: kickoff.addingTimeInterval(-60))
        #expect(needs)
        lease.update(needsPolling: needs, isPresented: true, isForeground: true)
        await h.waitForParkedPollLoop()  // immediate first poll completes, then the loop parks
        #expect(h.clock.pendingSleeps == 1)
        lease.update(needsPolling: needs, isPresented: true, isForeground: false)
        await settle()
        #expect(h.clock.pendingSleeps == 0)
        lease.update(needsPolling: false, isPresented: false, isForeground: true)
    }

    // MARK: Hero refresh targets (#11) through the production builder + store seam

    private var utcCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    private func heroGame(
        id: String, sport: Sport = .basketball, leagueSlug: String = "x", state: GameState,
        start: Date, homeTeam: String = "H"
    ) -> Game {
        let league = League(id: "\(sport.rawValue)/\(leagueSlug)", sport: sport, slug: leagueSlug, name: "X", abbreviation: "X")
        func side(_ team: String, home: Bool) -> Competitor {
            Competitor(
                key: TeamKey(leagueID: league.id, teamID: team), displayName: team, shortName: team,
                abbreviation: team, location: nil, colorHex: nil, alternateColorHex: nil, logoURL: nil,
                logoDarkURL: nil, score: nil, isHome: home)
        }
        return Game(
            id: id, league: league, startDate: start, name: "A at H", shortName: "A@H",
            status: GameStatus(state: state, shortDetail: "", detail: ""),
            away: side("A", home: false), home: side(homeTeam, home: true), broadcasts: [])
    }

    private func favorite(_ game: Game, team: String) -> FavoriteTeam {
        FavoriteTeam(key: TeamKey(leagueID: game.league.id, teamID: team), displayName: team, abbreviation: team)
    }

    /// Builds the feed exactly as `GamesView.content` does and publishes its hero targets to the
    /// store under `owner` — the seam the view's modifier runs on appear/change.
    private func buildAndPublish(
        store: ScheduleStore, owner: UUID, filter: FeedFilter = FeedFilter(),
        preferences: Preferences = Preferences(), tick: Date, stale: Set<String> = [],
        calendar: Calendar? = nil
    ) -> HomeFeed {
        let feed = HomeFeedBuilder.build(
            games: store.games, day: .today, filter: filter, preferences: preferences,
            now: store.feedNow(tick), calendar: calendar ?? .current, staleLiveGameIDs: stale)
        store.setHeroTargets(feed.heroTargetIDs, owner: owner)
        return feed
    }

    @Test func cachedGamesExposeHeroTargetsAtFeedBuildWithoutRefresh() {
        let live = heroGame(id: "live", state: .live, start: kickoff.addingTimeInterval(-3600))
        let store = ScheduleStore(previewGames: [live], feedNow: kickoff)
        let owner = UUID()
        let feed = buildAndPublish(store: store, owner: owner, tick: kickoff)
        #expect(feed.heroTargetIDs == ["live"])
        #expect(store.heroTargetIDs == ["live"])
        #expect(!store.isRefreshing)
        #expect(ScheduleStore.needsPolling(in: feed.pollingGames, now: kickoff))
    }

    @Test func emptyCacheExposesNoHeroTargets() {
        let store = ScheduleStore(previewGames: [], feedNow: kickoff)
        let owner = UUID()
        let feed = buildAndPublish(store: store, owner: owner, tick: kickoff)
        #expect(feed.isEmpty)
        #expect(store.heroTargetIDs.isEmpty)
        #expect(!ScheduleStore.needsPolling(in: feed.pollingGames, now: kickoff))
    }

    @Test func liveOnlyDelayedOnlyKeepsLeaseDemandWithoutHeroTarget() {
        let delayed = heroGame(id: "delayed", state: .live, start: kickoff.addingTimeInterval(-3600), homeTeam: "fav")
        let prefs = Preferences(favoriteTeams: [favorite(delayed, team: "fav")])
        let store = ScheduleStore(previewGames: [delayed], feedNow: kickoff)
        let owner = UUID()
        let feed = buildAndPublish(
            store: store, owner: owner, filter: FeedFilter(liveOnly: true), preferences: prefs,
            tick: kickoff, stale: ["delayed"])
        #expect(feed.heroTargetIDs.isEmpty)
        #expect(store.heroTargetIDs.isEmpty)
        #expect(ScheduleStore.needsPolling(in: feed.pollingGames, now: kickoff))
    }

    @Test func kickoffCrossingAddsHeroTargetAtMinuteRebuild() {
        let scheduled = heroGame(id: "g", state: .scheduled, start: kickoff)
        let store = ScheduleStore(previewGames: [scheduled])
        let owner = UUID()
        let before = buildAndPublish(store: store, owner: owner, tick: kickoff.addingTimeInterval(-10 * 60), calendar: utcCalendar)
        #expect(before.featured.map(\.id) == ["g"])
        #expect(store.heroTargetIDs.isEmpty)
        #expect(ScheduleStore.needsPolling(in: before.pollingGames, now: kickoff.addingTimeInterval(-10 * 60)))
        _ = buildAndPublish(store: store, owner: owner, tick: kickoff, calendar: utcCalendar)
        #expect(store.heroTargetIDs == ["g"])
        _ = buildAndPublish(store: store, owner: owner, tick: kickoff.addingTimeInterval(31 * 60), calendar: utcCalendar)
        #expect(store.heroTargetIDs.isEmpty)
    }

    @Test func finalRebuildRemovesHeroTarget() {
        let live = heroGame(id: "g", state: .live, start: kickoff.addingTimeInterval(-3600))
        let store = ScheduleStore(previewGames: [live], feedNow: kickoff)
        let owner = UUID()
        _ = buildAndPublish(store: store, owner: owner, tick: kickoff)
        #expect(store.heroTargetIDs == ["g"])
        let final = heroGame(id: "g", state: .final, start: kickoff.addingTimeInterval(-3600))
        let feed = HomeFeedBuilder.build(
            games: [final], day: .today, filter: FeedFilter(), preferences: Preferences(),
            now: kickoff, calendar: .current)
        store.setHeroTargets(feed.heroTargetIDs, owner: owner)
        #expect(store.heroTargetIDs.isEmpty)
        #expect(!ScheduleStore.needsPolling(in: feed.pollingGames, now: kickoff))
    }

    @Test func filterChangeRepublishesHeroTargets() {
        let live = heroGame(id: "live", state: .live, start: kickoff.addingTimeInterval(-3600))
        let store = ScheduleStore(previewGames: [live], feedNow: kickoff)
        let owner = UUID()
        _ = buildAndPublish(store: store, owner: owner, tick: kickoff)
        #expect(store.heroTargetIDs == ["live"])
        _ = buildAndPublish(store: store, owner: owner, filter: FeedFilter(sport: .hockey), tick: kickoff)
        #expect(store.heroTargetIDs.isEmpty)
    }

    @Test func multipleOwnersUnionIdempotentRepublishAndRemovalClears() {
        let basketball = heroGame(id: "b1", state: .live, start: kickoff.addingTimeInterval(-3600))
        let tennis = heroGame(id: "t1", sport: .tennis, state: .live, start: kickoff.addingTimeInterval(-3600))
        let store = ScheduleStore(previewGames: [basketball, tennis], feedNow: kickoff)
        let ownerA = UUID()
        let ownerB = UUID()
        _ = buildAndPublish(store: store, owner: ownerA, filter: FeedFilter(sport: .basketball), tick: kickoff)
        #expect(store.heroTargetIDs == ["b1"])
        _ = buildAndPublish(store: store, owner: ownerB, filter: FeedFilter(sport: .tennis), tick: kickoff)
        #expect(store.heroTargetIDs == ["b1", "t1"])
        _ = buildAndPublish(store: store, owner: ownerA, filter: FeedFilter(sport: .basketball), tick: kickoff)
        #expect(store.heroTargetIDs == ["b1", "t1"])
        store.removeHeroTargets(owner: ownerA)
        #expect(store.heroTargetIDs == ["t1"])
        store.removeHeroTargets(owner: ownerA)
        #expect(store.heroTargetIDs == ["t1"])
        store.removeHeroTargets(owner: ownerB)
        #expect(store.heroTargetIDs.isEmpty)
    }

    @Test func delayedFavoriteInHiddenLeaguePublishesHeroTarget() {
        let delayed = heroGame(id: "delayed", state: .live, start: kickoff.addingTimeInterval(-3600), homeTeam: "fav")
        var prefs = Preferences(favoriteTeams: [favorite(delayed, team: "fav")])
        prefs.hiddenLeagueIDs = [delayed.league.id]
        let store = ScheduleStore(previewGames: [delayed], feedNow: kickoff)
        let owner = UUID()
        let feed = buildAndPublish(store: store, owner: owner, preferences: prefs, tick: kickoff, stale: ["delayed"])
        #expect(feed.featured.map(\.id) == ["delayed"])
        #expect(feed.rows.isEmpty)
        #expect(store.heroTargetIDs == ["delayed"])
    }

    @Test func tennisAndMMAHeroesPublishAsTargets() {
        let tennis = heroGame(id: "t1", sport: .tennis, state: .live, start: kickoff.addingTimeInterval(-3600))
        let mma = heroGame(id: "m1", sport: .mma, state: .live, start: kickoff.addingTimeInterval(-3600))
        let store = ScheduleStore(previewGames: [tennis, mma], feedNow: kickoff)
        let owner = UUID()
        _ = buildAndPublish(store: store, owner: owner, tick: kickoff)
        #expect(store.heroTargetIDs == ["t1", "m1"])
    }

    /// Hosts the real `GamesView` so the appear/publish/disappear wiring itself is under test.
    private func hostedHeroTargetIDs(path: [GameRoute]) async throws -> Set<String> {
        let noon = Calendar.current.startOfDay(for: .now).addingTimeInterval(12 * 3600)
        let live = heroGame(id: "live", state: .live, start: noon.addingTimeInterval(-3600))
        let done = heroGame(id: "done", state: .final, start: noon.addingTimeInterval(-3600))
        let store = ScheduleStore(previewGames: [live, done], feedNow: noon)
        let root = GamesView(initialDay: .today, initialPath: path)
            .environment(store)
            .environment(PreviewData.preferencesStore())
            .environment(PreviewData.demoSourcesStore())
            .environment(PreviewData.matchStore())
            .environment(PlaybackCoordinator.preview())
            .environment(\.scenePhase, .active)
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else {
            Issue.record("no window scene")
            return ["<no-scene>"]
        }
        let window = UIWindow(windowScene: scene)
        defer {
            window.rootViewController = nil
            window.isHidden = true
            window.windowScene = nil
        }
        window.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
        window.rootViewController = UIHostingController(rootView: root)
        window.isHidden = false
        for _ in 0..<20 {
            window.layoutIfNeeded()
            try await Task.sleep(for: .milliseconds(50))
        }
        let ids = store.heroTargetIDs
        store.setLiveContentVisible(false, owner: UUID())
        return ids
    }

    @Test func visibleGamesViewPublishesLiveHeroTarget() async throws {
        #expect(try await hostedHeroTargetIDs(path: []) == ["live"])
    }

    @Test func gamesViewCoveredByFinalPagePublishesNoHeroTargets() async throws {
        #expect(try await hostedHeroTargetIDs(path: [.game(id: "done")]).isEmpty)
    }
}
