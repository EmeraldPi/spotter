import Foundation
import SpotterModels

public enum ScheduleRequestBuilder {
    public static func urls(for query: LeagueQuery, now: Date, calendar: Calendar) -> [URL] {
        // Personalized is a fallback: always one range URL with `sport`, never league-scoped, never per day.
        if query.endpoint == .personalized {
            guard query.leagueSlug == nil else { return [] }
            let range = "\(format(now, offset: -1, calendar))-\(format(now, offset: 2, calendar))"
            return [url(for: query, dates: range)].compactMap { $0 }
        }
        let dateStrings: [String]
        switch query.dates {
        case .range:
            dateStrings = ["\(format(now, offset: -1, calendar))-\(format(now, offset: 2, calendar))"]
        case .perDay:
            dateStrings = [format(now, offset: 0, calendar), format(now, offset: 1, calendar)]
        }
        return dateStrings.compactMap { url(for: query, dates: $0) }
    }

    private static func url(for query: LeagueQuery, dates: String) -> URL? {
        var components = URLComponents()
        components.scheme = "https"
        switch query.endpoint {
        case .header:
            components.host = "site.web.api.espn.com"
            components.path = "/apis/v2/scoreboard/header"
            var items = [URLQueryItem(name: "sport", value: query.sport.rawValue)]
            if let league = query.leagueSlug { items.append(URLQueryItem(name: "league", value: league)) }
            items.append(URLQueryItem(name: "dates", value: dates))
            if query.sport == .basketball, let groups = query.groups { items.append(URLQueryItem(name: "groups", value: groups)) }
            items.append(URLQueryItem(name: "limit", value: "500"))
            components.queryItems = items
        case .personalized:
            components.host = "site.api.espn.com"
            components.path = "/apis/personalized/v2/scoreboard/header"
            components.queryItems = [
                URLQueryItem(name: "sport", value: query.sport.rawValue),
                URLQueryItem(name: "dates", value: dates),
                URLQueryItem(name: "limit", value: "500"),
            ]
        case .siteScoreboard:
            guard let league = query.leagueSlug else { return nil }
            return siteScoreboardURL(sport: query.sport, leagueSlug: league, date: dates, groups: query.groups)
        }
        return components.url
    }

    /// Single-date site scoreboard URL: `dates` is one `yyyyMMdd` day, never a range.
    /// `groups` is included only for basketball (the planner passes it solely for NCAA slugs).
    public static func siteScoreboardURL(sport: Sport, leagueSlug: String, date: String, groups: String?) -> URL? {
        guard !leagueSlug.isEmpty else { return nil }
        var components = URLComponents()
        components.scheme = "https"
        components.host = "site.api.espn.com"
        components.path = "/apis/site/v2/sports/\(sport.rawValue)/\(leagueSlug)/scoreboard"
        var items = [URLQueryItem(name: "dates", value: date)]
        if sport == .basketball, let groups { items.append(URLQueryItem(name: "groups", value: groups)) }
        items.append(URLQueryItem(name: "limit", value: "500"))
        components.queryItems = items
        return components.url
    }

    /// `yyyyMMdd` for `date` in `calendar`'s timezone (the same convention `urls(for:)` uses).
    static func formattedDay(_ date: Date, calendar: Calendar) -> String {
        let style = Date.VerbatimFormatStyle(
            format: "\(year: .defaultDigits)\(month: .twoDigits)\(day: .twoDigits)",
            locale: Locale(identifier: "en_US_POSIX"),
            timeZone: calendar.timeZone,
            calendar: Calendar(identifier: .gregorian))
        return date.formatted(style)
    }

    private static func format(_ now: Date, offset: Int, _ calendar: Calendar) -> String {
        let day = calendar.date(byAdding: .day, value: offset, to: now) ?? now
        return formattedDay(day, calendar: calendar)
    }
}

/// Output of `ScheduleRequestPlanner.plan`: unique single-day site requests plus, for every target,
/// the original poll query to use when the target is ineligible or missing from its planned response.
public struct ScheduleRequestPlan: Sendable, Equatable {
    public struct Request: Sendable, Hashable {
        public let sport: Sport
        public let leagueSlug: String
        /// Single `yyyyMMdd` slate date in the league's `ScoreboardDatePolicy` timezone.
        public let date: String
        public let url: URL
        /// Event IDs this request covers, sorted. A target near a slate boundary may appear in
        /// its primary request and in one adjacent-date request.
        public let eventIDs: [String]
    }

    /// Unique site requests, sorted by sport, slug, then date. Identical URLs demanded by
    /// heroes, rows and simultaneous demand collapse into one entry.
    public let requests: [Request]
    /// The original production poll query for every target (also for planned ones): the fallback
    /// when a slug is ineligible or the expected event ID is missing from the planned response.
    public let fallbackQueriesByEventID: [String: LeagueQuery]
}

/// Builds a deduplicated single-day site-scoreboard plan for known games.
///
/// Pure planning only: production fetch routes are untouched. A target is planned onto the site
/// endpoint only when its (sport, slug) is in `eligibleLeagues` (default:
/// `LeagueCatalog.siteScoreboardEligibleLeagues`) and its sport is not tennis/MMA, which keep
/// their header paths. Dates derive from each event's scheduled instant in its league's
/// `ScoreboardDatePolicy` timezone, so yesterday's still-live game, UTC/local midnight,
/// tomorrow's game, non-US devices and DST all resolve to the event's own slate date.
/// Targets within 2 hours of a policy-midnight boundary also cover the adjacent slate date
/// (bounded: at most two dates per target, deduplicated across targets).
public enum ScheduleRequestPlanner {
    public struct Target: Sendable, Hashable {
        public let eventID: String
        public let sport: Sport
        /// Competition slug (e.g. "nba"); nil or unknown slugs fall back to the poll query.
        public let leagueSlug: String?
        public let scheduledStart: Date

        public init(eventID: String, sport: Sport, leagueSlug: String?, scheduledStart: Date) {
            self.eventID = eventID
            self.sport = sport
            self.leagueSlug = leagueSlug
            self.scheduledStart = scheduledStart
        }
    }

    /// Targets starting within this window of a policy-midnight boundary also cover the
    /// neighbouring slate date.
    static let adjacentWindow: TimeInterval = 2 * 60 * 60

    public static func plan(
        targets: [Target],
        calendar: Calendar,
        eligibleLeagues: Set<ScoreboardLeagueKey> = LeagueCatalog.siteScoreboardEligibleLeagues,
        datePolicy: (Sport, String?) -> ScoreboardDatePolicy = LeagueCatalog.scoreboardDatePolicy
    ) -> ScheduleRequestPlan {
        // Heroes, rows and simultaneous demand for one game dedupe to a single target.
        var seen: Set<String> = []
        var uniqueTargets: [Target] = []
        for target in targets where seen.insert(target.eventID).inserted {
            uniqueTargets.append(target)
        }

        var fallbackQueriesByEventID: [String: LeagueQuery] = [:]
        var covered: [RequestKey: Set<String>] = [:]
        for target in uniqueTargets {
            fallbackQueriesByEventID[target.eventID] = fallbackQuery(for: target)
            guard let slug = target.leagueSlug, !slug.isEmpty, !slug.contains("/"),
                  target.sport != .tennis, target.sport != .mma,
                  eligibleLeagues.contains(ScoreboardLeagueKey(sport: target.sport, slug: slug))
            else { continue }
            let policyCalendar = policyCalendar(datePolicy(target.sport, slug), injected: calendar)
            let dates = slateDates(for: target.scheduledStart, calendar: policyCalendar)
            for date in dates {
                covered[RequestKey(sport: target.sport, slug: slug, date: date), default: []].insert(target.eventID)
            }
        }

        let requests: [ScheduleRequestPlan.Request] = covered.compactMap { key, eventIDs in
            guard let url = ScheduleRequestBuilder.siteScoreboardURL(
                sport: key.sport, leagueSlug: key.slug, date: key.date,
                groups: groups(for: key.sport, slug: key.slug))
            else { return nil }
            return ScheduleRequestPlan.Request(
                sport: key.sport, leagueSlug: key.slug, date: key.date, url: url,
                eventIDs: eventIDs.sorted())
        }.sorted { ($0.sport.rawValue, $0.leagueSlug, $0.date) < ($1.sport.rawValue, $1.leagueSlug, $1.date) }
        return ScheduleRequestPlan(requests: requests, fallbackQueriesByEventID: fallbackQueriesByEventID)
    }

    private struct RequestKey: Hashable {
        let sport: Sport
        let slug: String
        let date: String
    }

    /// The production poll query for the target's league — unchanged for every target.
    /// Nil-slug targets resolve by sport through the catalog, so tennis keeps its
    /// per-day poll query instead of the sport-wide range default.
    private static func fallbackQuery(for target: Target) -> LeagueQuery {
        LeagueCatalog.pollQuery(sport: target.sport, leagueSlug: target.leagueSlug)
    }

    /// `groups=50` exists only for men's and women's college basketball site queries.
    private static func groups(for sport: Sport, slug: String) -> String? {
        guard sport == .basketball,
              slug == "mens-college-basketball" || slug == "womens-college-basketball"
        else { return nil }
        return "50"
    }

    private static func policyCalendar(_ policy: ScoreboardDatePolicy, injected: Calendar) -> Calendar {
        switch policy {
        case .eastern:
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = TimeZone(identifier: "America/New_York")!
            return calendar
        case .utc:
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = TimeZone(secondsFromGMT: 0)!
            return calendar
        case .deviceLocal:
            return injected
        }
    }

    /// The event's slate date, plus the adjacent date when the start is within
    /// `adjacentWindow` of the policy-midnight boundary on either side.
    private static func slateDates(for start: Date, calendar: Calendar) -> [String] {
        let dayStart = calendar.startOfDay(for: start)
        var dates = [ScheduleRequestBuilder.formattedDay(start, calendar: calendar)]
        if start.timeIntervalSince(dayStart) < adjacentWindow,
           let previous = calendar.date(byAdding: .day, value: -1, to: dayStart) {
            dates.append(ScheduleRequestBuilder.formattedDay(previous, calendar: calendar))
        } else if let nextDay = calendar.date(byAdding: .day, value: 1, to: dayStart),
                  nextDay.timeIntervalSince(start) < adjacentWindow {
            dates.append(ScheduleRequestBuilder.formattedDay(nextDay, calendar: calendar))
        }
        return dates.sorted()
    }
}
