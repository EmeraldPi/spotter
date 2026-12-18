import Foundation
import SpotterModels

public enum HomeFeedBuilder {
    public static let featuredLimit = 10
    /// How far either side of kickoff a scheduled game still counts as "starting soon" in Featured.
    public static let soonWindow: TimeInterval = 30 * 60

    public static func games(_ games: [Game], on day: ScheduleDay, now: Date, calendar: Calendar) -> [Game] {
        let startOfToday = calendar.startOfDay(for: now)
        guard let startOfTomorrow = calendar.date(byAdding: .day, value: 1, to: startOfToday),
            let startOfAfter = calendar.date(byAdding: .day, value: 2, to: startOfToday)
        else { return [] }
        return games.filter { game in
            switch day {
            case .today:
                return (game.startDate >= startOfToday && game.startDate < startOfTomorrow) || game.isLive(at: now)
            case .tomorrow:
                return game.startDate >= startOfTomorrow && game.startDate < startOfAfter && !game.isLive(at: now)
            }
        }
    }

    public static func build(
        games all: [Game], day: ScheduleDay, filter: FeedFilter, preferences: Preferences, now: Date, calendar: Calendar,
        staleLiveGameIDs: Set<String> = []
    ) -> HomeFeed {
        let dayGames = games(all, on: day, now: now, calendar: calendar)
        let present = Set(dayGames.map(\.league.sport))
        let availableSports = Sport.allCases.filter(present.contains)

        // Effective live: within the sport's validity ceiling and not coverage-stale. Stale games stay
        // reachable in their rows (day membership above still uses raw `isLive(at:)`) with their last
        // score, but lose live-only inclusion and live Featured priority — like an expired live game.
        func isEffectivelyLive(_ game: Game) -> Bool {
            game.isLive(at: now) && !staleLiveGameIDs.contains(game.id)
        }

        let filtered = dayGames.filter { game in
            (!filter.liveOnly || isEffectivelyLive(game)) && (filter.sport.map { $0 == game.league.sport } ?? true)
                && (!filter.favoritesOnly || involvesFavorite(game))
        }

        func involvesFavorite(_ g: Game) -> Bool {
            preferences.isFavorite(g.home.key) || preferences.isFavorite(g.away.key)
        }
        func byStart(_ a: Game, _ b: Game) -> Bool { (a.startDate, a.id) < (b.startDate, b.id) }

        // League-row bucket rank (owner decision 2026-12-17): non-final favorites first,
        // then live, then upcoming, then finals — favorite finals sit with the other
        // finals, since a finished game is not something to open the app for. Ascending
        // start time within each bucket.
        func leagueRank(_ game: Game) -> Int {
            if game.status.state == .final { return 3 }
            if involvesFavorite(game) { return 0 }
            if game.isLive(at: now) { return 1 }
            return 2
        }
        func byLeagueBucket(_ a: Game, _ b: Game) -> Bool {
            let rankA = leagueRank(a), rankB = leagueRank(b)
            if rankA != rankB { return rankA < rankB }
            return byStart(a, b)
        }

        // Starting soon: still scheduled and kickoff within `soonWindow` either side of `now` (the trailing half covers
        // ESPN not yet flipping a game that has just started).
        func isSoon(_ g: Game) -> Bool {
            g.status.state == .scheduled
                && g.startDate >= now.addingTimeInterval(-soonWindow) && g.startDate <= now.addingTimeInterval(soonWindow)
        }

        let candidates = filtered.filter { game in
            let favoriteEligible = game.status.state == .scheduled || game.isLive(at: now)
            guard isEffectivelyLive(game) || isSoon(game) || (favoriteEligible && involvesFavorite(game)) else {
                return false
            }
            return !preferences.hiddenLeagueIDs.contains(game.league.id) || involvesFavorite(game)
        }
        // Favorites lead the hero (owner decision 2026-12-17, superseding live-first):
        // live favorites, then the remaining favorites (starting-soon, later-scheduled,
        // update-delayed) ascending, then live others, then starting-soon others.
        let favorites = candidates.filter(involvesFavorite)
        let liveFavorites = favorites.filter(isEffectivelyLive).sorted(by: byStart)
        let otherFavorites = favorites.filter { !isEffectivelyLive($0) }.sorted(by: byStart)
        let liveOthers = candidates.filter { isEffectivelyLive($0) && !involvesFavorite($0) }.sorted(by: byStart)
        let soonOthers = candidates.filter { !involvesFavorite($0) && !isEffectivelyLive($0) && isSoon($0) }.sorted(by: byStart)
        let featured = Array(
            (liveFavorites + otherFavorites + liveOthers + soonOthers).prefix(featuredLimit))

        let grouped = Dictionary(
            grouping: filtered.filter { !preferences.hiddenLeagueIDs.contains($0.league.id) }, by: \.league.id)
        let rows = grouped.values
            .map { LeagueRow(league: $0[0].league, games: $0.sorted(by: byLeagueBucket)) }
            .sorted { a, b in
                let ia = preferences.leagueOrder.firstIndex(of: a.id)
                let ib = preferences.leagueOrder.firstIndex(of: b.id)
                switch (ia, ib) {
                case let (x?, y?) where x != y: return x < y
                case (_?, nil): return true
                case (nil, _?): return false
                default: break
                }
                if a.games.count != b.games.count { return a.games.count > b.games.count }
                if a.league.name != b.league.name { return a.league.name < b.league.name }
                return a.id < b.id
            }

        // Hero refresh targets (#11): the smallest Featured subset whose score can have changed —
        // believed live within the sport ceiling (effectively live, or update-delayed and still
        // within validity), or scheduled whose kickoff has arrived within the trailing soon window.
        // Distant-future favorites, future-soon games (no score yet), expired raw-live games and
        // finals stay cards without becoming refresh targets; out-of-window stale records are left
        // to ordinary discovery. Derived only from the rendered Featured list — no second ranking.
        let heroTargetIDs = Set(featured.filter { game in
            if game.isLive(at: now) { return true }
            guard game.status.state == .scheduled else { return false }
            return game.startDate <= now && game.startDate >= now.addingTimeInterval(-soonWindow)
        }.map(\.id))

        var feed = HomeFeed(
            featured: featured, rows: rows, availableSports: availableSports,
            staleLiveGameIDs: staleLiveGameIDs, heroTargetIDs: heroTargetIDs)
        if filter.liveOnly && !staleLiveGameIDs.isEmpty {
            feed.recoveryGames = dayGames.filter { game in
                staleLiveGameIDs.contains(game.id) && game.isLive(at: now)
                    && (filter.sport == nil || filter.sport == game.league.sport)
                    && (!filter.favoritesOnly || involvesFavorite(game))
                    && (!preferences.hiddenLeagueIDs.contains(game.league.id) || involvesFavorite(game))
            }
        }
        return feed
    }
}
