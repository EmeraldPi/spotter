import ESPNClient
import Foundation
import SpotterFeed
import SpotterModels
import Storage
@testable import Spotter

/// Offline baseline spec for Live Score Freshness #03: a synthetic cached Bradford–Manchester City
/// game (`401932185`, 39′, 0–2) plus a second game in the same competition/date, driven through the
/// real `ScheduleStore`/`ESPNScheduleClient` with a `GatedScheduleLoader` and a manual clock.
/// Payloads are generated to the same spec as `SpotterKit/Tests/ESPNClientTests/Fixtures/baseline-*.json`
/// (hosted tests cannot read package fixtures from the app bundle). This is a reconstruction for
/// characterization, not the phone's observed ESPN response.
@MainActor
enum ScheduleBaseline {
    static let bradfordID = "401932185"
    static let secondID = "401932186"
    static let nbaID = "700000001"

    // URL substrings distinguishing discovery from league polls (`sport=…&league=…`).
    // Note: `soccerDiscovery` also matches the personalized fallback URL
    // (`/apis/personalized/v2/scoreboard/header?sport=soccer&dates=…`), so a 404 route on it
    // fails the fallback leg too; tests asserting fallback behavior must account for that.
    static let soccerDiscovery = "sport=soccer&dates="
    static let soccerLeague = "league=eng.1"
    static let hockeyDiscovery = "sport=hockey&dates="
    static let nbaLeague = "league=nba"
    /// #09: live NBA polls plan onto the single-date site scoreboard; discovery and the
    /// bounded fallback keep the header query above. Poll routes/holds/waits in baseline
    /// tests use this substring; seeding (full discovery) keeps `nbaLeague`.
    static let nbaSiteLeague = "/sports/basketball/nba/scoreboard"
    /// #10: live `eng.1` soccer polls plan onto the single-date site scoreboard (UTC
    /// slate); discovery stays the sport-wide header query and the bounded fallback keeps
    /// the `eng.1` header poll query above (`soccerLeague`). Poll routes/holds/waits in
    /// the #10 site tests use this substring; seeding keeps header discovery.
    static let soccerSiteLeague = "/sports/soccer/eng.1/scoreboard"

    /// Eligibility for the pre-#10 header-path suites (baseline characterization and #05
    /// reconciliation): the production default with ALL enabled soccer slugs removed, so
    /// soccer polls keep the exact header path those tests pin while every other league
    /// (e.g. NBA, site-routed since #09) keeps its production routing. Site routing for
    /// the soccer slugs themselves is pinned by the #10 tests, mirroring the #09 `[]` seam.
    /// (Parent correction: production keys minus every soccer key, derived by sport
    /// so future soccer catalog additions cannot silently leak into header-path tests.)
    static let soccerHeaderEligibility: Set<ScoreboardLeagueKey> =
        LeagueCatalog.siteScoreboardEligibleLeagues.filter { $0.sport != .soccer }

    /// Calendar-aligned kickoff: today (local) and at most 1 h ago, so feed day-membership
    /// assertions are meaningful at any local time (incl. shortly after midnight, where a plain
    /// `now-1h` kickoff falls yesterday and today-feed exclusions become vacuous).
    static func alignedKickoff(now: Date = Date(), calendar: Calendar = .current) -> Date {
        max(calendar.startOfDay(for: now), now.addingTimeInterval(-3600))
    }

    /// Deterministic NBA poll instant (#09): usually now−1h, clamped so the Eastern-slate
    /// plan is exactly one site request (at least 2h from both Eastern midnights — the
    /// planner emits an adjacent date only strictly inside 2h) and the age stays strictly
    /// inside basketball's 5h live ceiling. Same derivation as the reconciliation suite's
    /// `ncaamKickoff` (pinned equal there across DST boundaries). The NBA seed in
    /// `seededStore` uses this date so poll request/byte pins are wall-clock independent;
    /// soccer keeps `alignedKickoff` for feed assertions.
    ///
    /// Clamps are absolute intervals from the bracketing midnights, calendar-aware on
    /// 23h/24h/25h days. Early clamp stays exactly `dayStart−2h`: the branch triggers
    /// for now < dayStart+3h, so age < 5h holds strictly, and distance-to-midnight is
    /// exactly 2h (not strictly inside the planner's adjacent window). A −2.5h early
    /// clamp would age to 5h10m at now = dayStart+2h40m — over the strict ceiling.
    /// Late clamp is `nextDayStart−2.5h` (absolute): on the 25h fall-back day the old
    /// `dayStart+20h` sat 5.5h before a Nov 2 00:30 EST `now`, aging the game past the
    /// ceiling; −2.5h from the next midnight keeps age < 3.5h and distance ≥ 2.5h.
    static func easternSafeKickoff(now: Date = Date()) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        let candidate = now.addingTimeInterval(-3600)
        let dayStart = calendar.startOfDay(for: candidate)
        guard let nextDayStart = calendar.date(byAdding: .day, value: 1, to: dayStart) else { return candidate }
        let safe: TimeInterval = 2 * 3600
        if candidate.timeIntervalSince(dayStart) >= safe, nextDayStart.timeIntervalSince(candidate) >= safe {
            return candidate
        }
        if candidate.timeIntervalSince(dayStart) < safe {
            return dayStart.addingTimeInterval(-safe)
        }
        return nextDayStart.addingTimeInterval(-2.5 * 3600)
    }

    /// Deterministic soccer poll instant (#10): an instant in the past, strictly inside
    /// soccer's 4h live ceiling, at least 2h from both UTC midnights (soccer plans on the
    /// UTC slate, so the planner emits exactly one date) — at any wall-clock time,
    /// including near UTC midnight. UTC has no DST, so the derivation is pure interval
    /// arithmetic on the UTC day containing `now`:
    /// - `now` in [00:00, 02:00) UTC: kickoff = UTC midnight \u{2212} 2h (age 2\u{2013}4h, exactly 2h
    ///   before the boundary);
    /// - `now` in [02:00, 03:00) UTC: kickoff = midnight + 2h (age 0\u{2013}1h, exactly 2h after);
    /// - `now` in [03:00, 23:00) UTC: kickoff = now \u{2212} 1h (inside the safe band);
    /// - `now` in [23:00, 24:00) UTC: kickoff = midnight + 22h (age 1\u{2013}2h, exactly 2h
    ///   before the next boundary).
    /// Exactly-2h distances do not trip the planner's strictly-inside-2h adjacent window.
    static func utcSafeKickoff(now: Date = Date()) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let dayStart = calendar.startOfDay(for: now)
        let sinceMidnight = now.timeIntervalSince(dayStart)
        let hour: TimeInterval = 3600
        if sinceMidnight < 2 * hour { return dayStart.addingTimeInterval(-2 * hour) }
        if sinceMidnight < 3 * hour { return dayStart.addingTimeInterval(2 * hour) }
        if sinceMidnight < 23 * hour { return now.addingTimeInterval(-hour) }
        return dayStart.addingTimeInterval(22 * hour)
    }

    /// Hosted soccer poll instant (#10): the calendar-aligned kickoff (today-local, at most
    /// 1h ago) when it already sits in the UTC-safe band (at least 2h from both UTC
    /// midnights, so exactly one site request plans), otherwise `utcSafeKickoff`. Always
    /// in the past and strictly inside soccer's 4h live ceiling; the aligned branch keeps
    /// feed day-membership assertions meaningful wherever the aligned instant is safe.
    static func soccerKickoff(now: Date = Date(), calendar: Calendar = .current) -> Date {
        let aligned = alignedKickoff(now: now, calendar: calendar)
        var utcCalendar = Calendar(identifier: .gregorian)
        utcCalendar.timeZone = TimeZone(identifier: "UTC")!
        let dayStart = utcCalendar.startOfDay(for: aligned)
        let hour: TimeInterval = 3600
        if aligned >= dayStart.addingTimeInterval(2 * hour), aligned <= dayStart.addingTimeInterval(22 * hour) {
            return aligned
        }
        return utcSafeKickoff(now: now)
    }

    /// Identity of the snapshot cache file for save counting: `JSONFileStore.save` writes with
    /// `.atomic`, replacing the file, so each save yields a new `.systemFileNumber`. Comparing
    /// identities sampled either side of an operation gives exact written/not-written evidence
    /// per operation without production hooks.
    enum SnapshotIdentity: Equatable, Sendable {
        case missing
        case present(NSNumber)
        case unreadable(String)
    }

    static func snapshotIdentity(at file: URL) -> SnapshotIdentity {
        do {
            let attributes = try FileManager.default.attributesOfItem(atPath: file.path)
            guard let number = attributes[.systemFileNumber] as? NSNumber else {
                return .unreadable("missing-systemFileNumber")
            }
            return .present(number)
        } catch let error as NSError {
            // 4 = NSFileNoSuchFileError, 260 = NSFileReadNoSuchFileError (missing file or parent dir).
            if error.domain == NSCocoaErrorDomain, error.code == 4 || error.code == 260 {
                return .missing
            }
            return .unreadable("\(error.domain):\(error.code)")
        }
    }

    static var emptyHeader: Data { Data(#"{"sports":[]}"#.utf8) }
    static var emptyCollegeFootball: Data {
        Data(#"{"events":[],"leagues":[{"slug":"college-football"}]}"#.utf8)
    }

    /// One synthetic header event. Scores are away/home, matching decoder competitor order.
    struct EventSpec: Sendable {
        var id: String
        var awayName: String
        var awayTeamID: String
        var awayAbbreviation: String
        var homeName: String
        var homeTeamID: String
        var homeAbbreviation: String
        var state: String
        var shortDetail: String
        var awayScore: String
        var homeScore: String

        init(
            id: String, awayName: String, awayTeamID: String, awayAbbreviation: String,
            homeName: String, homeTeamID: String, homeAbbreviation: String,
            state: String, shortDetail: String, awayScore: String, homeScore: String
        ) {
            self.id = id
            self.awayName = awayName
            self.awayTeamID = awayTeamID
            self.awayAbbreviation = awayAbbreviation
            self.homeName = homeName
            self.homeTeamID = homeTeamID
            self.homeAbbreviation = homeAbbreviation
            self.state = state
            self.shortDetail = shortDetail
            self.awayScore = awayScore
            self.homeScore = homeScore
        }
    }

    /// Bradford (home) v Manchester City (away): cached reconstruction at 39′, 0–2.
    static func bradford(state: String = "in", minute: String = "39'", awayScore: String = "2", homeScore: String = "0") -> EventSpec {
        EventSpec(
            id: bradfordID, awayName: "Manchester City", awayTeamID: "902", awayAbbreviation: "MCI",
            homeName: "Bradford", homeTeamID: "901", homeAbbreviation: "BRA",
            state: state, shortDetail: minute, awayScore: awayScore, homeScore: homeScore)
    }

    /// Second game sharing the soccer/eng.1 competition and kickoff date.
    static func secondSoccer(state: String = "in", minute: String = "39'", awayScore: String = "1", homeScore: String = "1") -> EventSpec {
        EventSpec(
            id: secondID, awayName: "Eastvale", awayTeamID: "903", awayAbbreviation: "EAS",
            homeName: "Westport", homeTeamID: "904", homeAbbreviation: "WES",
            state: state, shortDetail: minute, awayScore: awayScore, homeScore: homeScore)
    }

    static func nba(state: String = "in", detail: String = "Q2", awayScore: String = "40", homeScore: String = "38") -> EventSpec {
        EventSpec(
            id: nbaID, awayName: "Harbor City", awayTeamID: "905", awayAbbreviation: "HAR",
            homeName: "Capital", homeTeamID: "906", homeAbbreviation: "CAP",
            state: state, shortDetail: detail, awayScore: awayScore, homeScore: homeScore)
    }

    /// Minimal tolerant header payload (the decoder needs only these fields) for one league.
    static func header(
        sport: String, slug: String, leagueName: String, abbreviation: String,
        kickoff: Date, events: [EventSpec]
    ) -> Data {
        let formatter = ISO8601DateFormatter()
        let date = formatter.string(from: kickoff)
        let eventObjects: [[String: Any]] = events.map { event in
            [
                "id": event.id,
                "date": date,
                "name": "\(event.awayName) at \(event.homeName)",
                "shortName": "\(event.awayAbbreviation) @ \(event.homeAbbreviation)",
                "status": event.state,
                "fullStatus": ["type": ["state": event.state, "completed": event.state == "post", "shortDetail": event.shortDetail, "detail": event.shortDetail]],
                "competitors": [
                    ["id": event.awayTeamID, "homeAway": "away", "displayName": event.awayName, "abbreviation": event.awayAbbreviation, "score": event.awayScore],
                    ["id": event.homeTeamID, "homeAway": "home", "displayName": event.homeName, "abbreviation": event.homeAbbreviation, "score": event.homeScore],
                ],
            ]
        }
        let root: [String: Any] = ["sports": [["slug": sport, "leagues": [["slug": slug, "name": leagueName, "abbreviation": abbreviation, "events": eventObjects]]]]]
        return try! JSONSerialization.data(withJSONObject: root, options: [.sortedKeys])
    }

    static func soccerPayload(kickoff: Date, bradford: EventSpec, second: EventSpec) -> Data {
        header(sport: "soccer", slug: "eng.1", leagueName: "Premier League", abbreviation: "EPL", kickoff: kickoff, events: [bradford, second])
    }

    static func soccerPayload(kickoff: Date, events: [EventSpec]) -> Data {
        header(sport: "soccer", slug: "eng.1", leagueName: "Premier League", abbreviation: "EPL", kickoff: kickoff, events: events)
    }

    static func nbaPayload(kickoff: Date, game: EventSpec) -> Data {
        header(sport: "basketball", slug: "nba", leagueName: "NBA", abbreviation: "NBA", kickoff: kickoff, events: [game])
    }

    /// Site-scoreboard shape of the same synthetic NBA game (#09 poll path):
    /// `{"leagues":[{slug…}],"events":[{…,"status":{"type":…},"competitions":[{competitors:[{team:{…}}]}]}]}`.
    /// Decodes through the real `ESPNScoreboardDecoder` to the same identities/scores as
    /// `nbaPayload`; only the envelope differs, which is exactly the route under test.
    static func nbaSitePayload(kickoff: Date, game: EventSpec) -> Data {
        let formatter = ISO8601DateFormatter()
        let date = formatter.string(from: kickoff)
        func siteCompetitor(_ teamID: String, _ side: String, _ name: String, _ abbreviation: String, _ score: String) -> [String: Any] {
            ["id": teamID, "homeAway": side, "score": score,
             "team": ["id": teamID, "displayName": name, "abbreviation": abbreviation]]
        }
        let statusType: [String: Any] = ["state": game.state, "completed": game.state == "post", "shortDetail": game.shortDetail, "detail": game.shortDetail]
        let event: [String: Any] = [
            "id": game.id,
            "date": date,
            "name": "\(game.awayName) at \(game.homeName)",
            "shortName": "\(game.awayAbbreviation) @ \(game.homeAbbreviation)",
            "status": ["type": statusType],
            "competitions": [[
                "status": ["type": statusType],
                "competitors": [
                    siteCompetitor(game.awayTeamID, "away", game.awayName, game.awayAbbreviation, game.awayScore),
                    siteCompetitor(game.homeTeamID, "home", game.homeName, game.homeAbbreviation, game.homeScore),
                ],
            ]],
        ]
        let root: [String: Any] = [
            "leagues": [["slug": "nba", "name": "NBA", "abbreviation": "NBA"]],
            "events": [event],
        ]
        return try! JSONSerialization.data(withJSONObject: root, options: [.sortedKeys])
    }

    /// Site-scoreboard shape of synthetic `eng.1` soccer events (#10 poll path):
    /// `{"leagues":[{slug…}],"events":[{…,"status":{"type":…},"competitions":[{competitors:[{team:{…}}]}]}]}`.
    /// Decodes through the real `ESPNScoreboardDecoder` to the same identities/scores as the
    /// header payloads; only the envelope differs, which is exactly the route under test.
    static func soccerSitePayload(kickoff: Date, events: [EventSpec]) -> Data {
        let formatter = ISO8601DateFormatter()
        let date = formatter.string(from: kickoff)
        func siteCompetitor(_ teamID: String, _ side: String, _ name: String, _ abbreviation: String, _ score: String) -> [String: Any] {
            ["id": teamID, "homeAway": side, "score": score,
             "team": ["id": teamID, "displayName": name, "abbreviation": abbreviation]]
        }
        let eventObjects: [[String: Any]] = events.map { event in
            let statusType: [String: Any] = ["state": event.state, "completed": event.state == "post", "shortDetail": event.shortDetail, "detail": event.shortDetail]
            return [
                "id": event.id,
                "date": date,
                "name": "\(event.awayName) at \(event.homeName)",
                "shortName": "\(event.awayAbbreviation) @ \(event.homeAbbreviation)",
                "status": ["type": statusType],
                "competitions": [[
                    "status": ["type": statusType],
                    "competitors": [
                        siteCompetitor(event.awayTeamID, "away", event.awayName, event.awayAbbreviation, event.awayScore),
                        siteCompetitor(event.homeTeamID, "home", event.homeName, event.homeAbbreviation, event.homeScore),
                    ],
                ]],
            ]
        }
        let root: [String: Any] = [
            "leagues": [["slug": "eng.1", "name": "Premier League", "abbreviation": "EPL"]],
            "events": eventObjects,
        ]
        return try! JSONSerialization.data(withJSONObject: root, options: [.sortedKeys])
    }

    /// The games a payload decodes to through the real header decoder — used to seed caches so
    /// "unchanged" comparisons exercise real decoded equality, not hand-built copies.
    static func decodedGames(_ payload: Data) throws -> [Game] {
        try ESPNHeaderDecoder.decode(payload)
    }

    /// Loader whose unmatched requests answer the empty header body; the site-scoreboard college
    /// football query gets its empty decodable shape. Routes match by longest substring
    /// (ties: earliest registered), so specific routes win over a catch-all in any order.
    static func baselineLoader() -> GatedScheduleLoader {
        let loader = GatedScheduleLoader(payload: emptyHeader)
        return loader
    }

    static func installCollegeFootballRoute(on loader: GatedScheduleLoader) async {
        await loader.setRoute(matching: "/sports/football/college-football/scoreboard", steps: [.ok(emptyCollegeFootball)])
    }

    /// Real store over the gated loader, manual clock, and an explicit temp cache file.
    /// `eligibleLeagues` defaults to production eligibility; only suites whose subject is
    /// the original header poll path pass a reduced set (see `soccerHeaderEligibility`).
    static func makeStore(
        loader: GatedScheduleLoader, cache: JSONFileStore<ScheduleSnapshot>, clock: ManualPlaybackClock,
        eligibleLeagues: Set<ScoreboardLeagueKey> = LeagueCatalog.siteScoreboardEligibleLeagues,
        heroPrioritizationEnabled: Bool = true
    ) -> ScheduleStore {
        ScheduleStore(
            client: ESPNScheduleClient(loader: loader, sleep: { _ in }),
            cache: cache,
            sleep: { try await clock.sleep($0) },
            elapsed: { clock.now },
            siteScoreboardEligibleLeagues: eligibleLeagues,
            heroPrioritizationEnabled: heroPrioritizationEnabled)
    }

    /// A temp cache file pre-seeded with `games` as the last snapshot; caller removes the file.
    static func seededCache(games: [Game], fetchedAt: Date) async throws -> (JSONFileStore<ScheduleSnapshot>, URL) {
        let file = URL.temporaryDirectory.appending(path: "SpotterBaseline-\(UUID().uuidString)/schedule.json")
        let cache = JSONFileStore<ScheduleSnapshot>(fileURL: file)
        try await cache.save(ScheduleSnapshot(fetchedAt: fetchedAt, games: games))
        return (cache, file)
    }

    static func emptyCache() -> (JSONFileStore<ScheduleSnapshot>, URL) {
        let file = URL.temporaryDirectory.appending(path: "SpotterBaseline-\(UUID().uuidString)/schedule.json")
        return (JSONFileStore<ScheduleSnapshot>(fileURL: file), file)
    }

    /// The real feed builder selection for the store's current games/staleness, at explicit `now`.
    static func feed(store: ScheduleStore, now: Date) -> HomeFeed {
        HomeFeedBuilder.build(
            games: store.games, day: .today, filter: FeedFilter(), preferences: Preferences(),
            now: now, calendar: .current, staleLiveGameIDs: store.staleLiveGameIDs)
    }

    /// "39' 0–2" style line for assertions/docs: shortDetail plus home–away scores.
    static func scoreLine(_ game: Game?) -> String {
        guard let game else { return "<missing>" }
        return "\(game.status.shortDetail) \(game.home.score ?? "-")–\(game.away.score ?? "-") \(game.status.state.rawValue)"
    }
}
