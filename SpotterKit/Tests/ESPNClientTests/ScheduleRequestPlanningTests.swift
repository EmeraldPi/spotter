import Foundation
import SpotterModels
import Testing

@testable import ESPNClient

@Suite struct ScheduleRequestPlanningTests {
    static func calendar(_ id: String) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: id)!
        return calendar
    }

    static let newYork = calendar("America/New_York")
    static let tokyo = calendar("Asia/Tokyo")

    /// 2026-11-17 12:00 America/New_York (same instant as ScheduleRequestBuilderTests.noon).
    static let noon = Date(timeIntervalSince1970: 1_794_934_800)

    func date(_ iso: String) -> Date {
        ISO8601DateFormatter().date(from: iso)!
    }

    func target(_ id: String, _ sport: Sport, _ slug: String?, _ start: String) -> ScheduleRequestPlanner.Target {
        ScheduleRequestPlanner.Target(eventID: id, sport: sport, leagueSlug: slug, scheduledStart: date(start))
    }

    static let nbaEligible: Set<ScoreboardLeagueKey> = [ScoreboardLeagueKey(sport: .basketball, slug: "nba")]

    // MARK: - Dedup and coverage

    @Test func twoSameLeagueHeroesShareOneSiteRequest() {
        let plan = ScheduleRequestPlanner.plan(
            targets: [
                target("4011", .basketball, "nba", "2026-11-18T00:30:00Z"),
                target("4012", .basketball, "nba", "2026-11-18T01:30:00Z"),
            ],
            calendar: Self.newYork, eligibleLeagues: Self.nbaEligible)
        #expect(plan.requests.count == 1)
        #expect(plan.requests[0].eventIDs == ["4011", "4012"])
        #expect(
            plan.requests[0].url.absoluteString
                == "https://site.api.espn.com/apis/site/v2/sports/basketball/nba/scoreboard?dates=20261117&limit=500")
        // The planned URL is a valid site-scoreboard label for the matching query.
        #expect(
            ScheduleRequestLabel(
                url: plan.requests[0].url,
                query: LeagueQuery(sport: .basketball, leagueSlug: "nba", endpoint: .siteScoreboard)) != nil)
        // Numerical note: 00:30Z/01:30Z are 19:30/20:30 EST on Nov 17 — one Eastern slate.
    }

    @Test func duplicateTargetsFromHeroesAndRowsDedupe() {
        let one = target("4011", .basketball, "nba", "2026-11-18T00:30:00Z")
        let plan = ScheduleRequestPlanner.plan(
            targets: [one, one], calendar: Self.newYork, eligibleLeagues: Self.nbaEligible)
        #expect(plan.requests.count == 1)
        #expect(plan.requests[0].eventIDs == ["4011"])
        #expect(plan.fallbackQueriesByEventID.count == 1)
    }

    @Test func oneLeagueAcrossTwoDatesMakesTwoKeys() {
        let plan = ScheduleRequestPlanner.plan(
            targets: [
                target("4011", .basketball, "nba", "2026-11-17T19:00:00Z"),  // Nov 17 14:00 EST
                target("4012", .basketball, "nba", "2026-11-18T19:00:00Z"),  // Nov 18 14:00 EST
            ],
            calendar: Self.newYork, eligibleLeagues: Self.nbaEligible)
        #expect(plan.requests.map(\.date) == ["20261117", "20261118"])
        #expect(plan.requests[0].eventIDs == ["4011"])
        #expect(plan.requests[1].eventIDs == ["4012"])
    }

    @Test func twoSportsMakeSeparateRequests() {
        let eligible: Set<ScoreboardLeagueKey> = [
            ScoreboardLeagueKey(sport: .basketball, slug: "nba"),
            ScoreboardLeagueKey(sport: .football, slug: "nfl"),
        ]
        let plan = ScheduleRequestPlanner.plan(
            targets: [
                target("4011", .basketball, "nba", "2026-11-17T19:00:00Z"),
                target("5011", .football, "nfl", "2026-11-17T19:00:00Z"),
            ],
            calendar: Self.newYork, eligibleLeagues: eligible)
        #expect(plan.requests.count == 2)
        let urls = plan.requests.map { $0.url.absoluteString }
        #expect(urls.contains("https://site.api.espn.com/apis/site/v2/sports/basketball/nba/scoreboard?dates=20261117&limit=500"))
        #expect(urls.contains("https://site.api.espn.com/apis/site/v2/sports/football/nfl/scoreboard?dates=20261117&limit=500"))
    }

    // MARK: - Eligibility and fallback

    @Test func unverifiedSoccerSlugKeepsOriginalPollFallbackOnly() {
        // #10: a soccer slug outside the eligible set (here `uefa.champions_league`, which
        // has no in-repo provenance) never plans site requests under the default set —
        // production poll behavior (the header poll query) is the fallback only. No wildcard.
        let plan = ScheduleRequestPlanner.plan(
            targets: [target("7041", .soccer, "uefa.champions_league", "2026-11-17T20:00:00Z")], calendar: Self.newYork)
        #expect(plan.requests.isEmpty)
        let fallback = plan.fallbackQueriesByEventID["7041"]
        #expect(fallback == LeagueCatalog.pollQuery(for: League(id: "soccer/uefa.champions_league", sport: .soccer, slug: "uefa.champions_league", name: "UCL", abbreviation: "UCL")))
        #expect(fallback?.endpoint == .header)
        #expect(fallback?.dates == .range)
    }

    @Test func missingSlugFallsBackToSportWideQuery() {
        let plan = ScheduleRequestPlanner.plan(
            targets: [target("7011", .soccer, nil, "2026-11-17T20:00:00Z")],
            calendar: Self.newYork, eligibleLeagues: [ScoreboardLeagueKey(sport: .soccer, slug: "eng.1")])
        #expect(plan.requests.isEmpty)
        #expect(plan.fallbackQueriesByEventID["7011"] == LeagueQuery(sport: .soccer, leagueSlug: nil))
    }

    @Test func nilSlugTennisFallsBackToPerDayPollQuery() {
        let plan = ScheduleRequestPlanner.plan(
            targets: [target("8002", .tennis, nil, "2026-11-17T15:00:00Z")],
            calendar: Self.newYork, eligibleLeagues: [ScoreboardLeagueKey(sport: .tennis, slug: "atp")])
        #expect(plan.requests.isEmpty)
        #expect(plan.fallbackQueriesByEventID["8002"] == LeagueQuery(sport: .tennis, leagueSlug: nil, endpoint: .header, dates: .perDay))
    }

    @Test func unsupportedSlugFallsBackOnly() {
        let plan = ScheduleRequestPlanner.plan(
            targets: [target("4019", .basketball, "nba-g-league", "2026-11-17T19:00:00Z")],
            calendar: Self.newYork, eligibleLeagues: Self.nbaEligible)
        #expect(plan.requests.isEmpty)
        #expect(plan.fallbackQueriesByEventID["4019"] == LeagueQuery(sport: .basketball, leagueSlug: "nba-g-league"))
    }

    @Test func tennisAndMMAneverPlanSiteRequests() {
        let eligible: Set<ScoreboardLeagueKey> = [
            ScoreboardLeagueKey(sport: .tennis, slug: "atp"),
            ScoreboardLeagueKey(sport: .mma, slug: "ufc"),
        ]
        let plan = ScheduleRequestPlanner.plan(
            targets: [
                target("8001", .tennis, "atp", "2026-11-17T15:00:00Z"),
                target("9001", .mma, "ufc", "2026-11-18T03:00:00Z"),
            ],
            calendar: Self.newYork, eligibleLeagues: eligible)
        #expect(plan.requests.isEmpty)
        #expect(plan.fallbackQueriesByEventID["8001"] == LeagueQuery(sport: .tennis, leagueSlug: nil, endpoint: .header, dates: .perDay))
        #expect(plan.fallbackQueriesByEventID["9001"] == LeagueQuery(sport: .mma, leagueSlug: "ufc", endpoint: .header, dates: .range))
    }

    @Test func collegeFootballIsDefaultEligibleWithSingleEventDate() {
        let plan = ScheduleRequestPlanner.plan(
            targets: [target("4017001", .football, "college-football", "2026-11-17T17:00:00Z")],
            calendar: Self.newYork)
        #expect(plan.requests.count == 1)
        #expect(plan.requests[0].url.absoluteString == "https://site.api.espn.com/apis/site/v2/sports/football/college-football/scoreboard?dates=20261117&limit=500")
        // Fallback remains the production per-day site query, unchanged.
        let fallback = plan.fallbackQueriesByEventID["4017001"]
        #expect(fallback?.endpoint == .siteScoreboard)
        #expect(fallback?.dates == .perDay)
    }

    @Test func collegeBasketballSiteQueryAddsGroups50OnlyForNCAA() {
        let eligible: Set<ScoreboardLeagueKey> = [
            ScoreboardLeagueKey(sport: .basketball, slug: "mens-college-basketball"),
            ScoreboardLeagueKey(sport: .basketball, slug: "womens-college-basketball"),
            ScoreboardLeagueKey(sport: .basketball, slug: "nba"),
        ]
        let plan = ScheduleRequestPlanner.plan(
            targets: [
                target("4011", .basketball, "mens-college-basketball", "2026-11-17T19:00:00Z"),
                target("4012", .basketball, "womens-college-basketball", "2026-11-17T19:00:00Z"),
                target("4013", .basketball, "nba", "2026-11-17T19:00:00Z"),
            ],
            calendar: Self.newYork, eligibleLeagues: eligible)
        #expect(plan.requests.count == 3)
        for request in plan.requests {
            let url = request.url.absoluteString
            let isNCAA = url.contains("college-basketball")
            #expect(url.contains("groups=50") == isNCAA, "groups=50 iff NCAA: \(url)")
            #expect(url.contains("limit=500"))
        }
    }

    // MARK: - Date policy

    @Test func earlyUTCGameBelongsToPrecedingEasternSlate() {
        // 02:00Z Nov 18 = 21:00 EST Nov 17: Eastern date, and >2h before midnight so no adjacent key.
        let plan = ScheduleRequestPlanner.plan(
            targets: [target("4011", .basketball, "nba", "2026-11-18T02:00:00Z")],
            calendar: Self.newYork, eligibleLeagues: Self.nbaEligible)
        #expect(plan.requests.map(\.date) == ["20261117"])
    }

    @Test func startedYesterdayStillLiveUsesEventDateNotToday() {
        // Event started Nov 17 18:00 EST; planned while "today" (injected calendar) is Nov 18 in Tokyo.
        let plan = ScheduleRequestPlanner.plan(
            targets: [target("4011", .basketball, "nba", "2026-11-17T23:00:00Z")],
            calendar: Self.tokyo, eligibleLeagues: Self.nbaEligible)
        #expect(plan.requests.map(\.date) == ["20261117"])
    }

    @Test func utcMidnightSplitsByLeaguePolicy() {
        // 00:30Z Nov 18: UTC date Nov 18 for soccer; Eastern date Nov 17 (19:30 EST) for the NBA.
        let soccer = ScheduleRequestPlanner.plan(
            targets: [target("7041", .soccer, "eng.1", "2026-11-18T00:30:00Z")],
            calendar: Self.newYork, eligibleLeagues: [ScoreboardLeagueKey(sport: .soccer, slug: "eng.1")])
        #expect(soccer.requests.map(\.date) == ["20261117", "20261118"])  // adjacent previous within 2h of UTC midnight
        #expect(soccer.requests.last { $0.date == "20261118" }?.eventIDs == ["7041"])

        let nba = ScheduleRequestPlanner.plan(
            targets: [target("4011", .basketball, "nba", "2026-11-18T00:30:00Z")],
            calendar: Self.newYork, eligibleLeagues: Self.nbaEligible)
        #expect(nba.requests.map(\.date) == ["20261117"])
    }

    @Test func nonUSDeviceCalendarDoesNotMoveEasternSlate() {
        // 02:00Z Nov 18 is 11:00 Nov 18 in Tokyo, but still the Nov 17 Eastern slate.
        let plan = ScheduleRequestPlanner.plan(
            targets: [target("4011", .basketball, "nba", "2026-11-18T02:00:00Z")],
            calendar: Self.tokyo, eligibleLeagues: Self.nbaEligible)
        #expect(plan.requests.map(\.date) == ["20261117"])
    }

    @Test func deviceLocalPolicyUsesInjectedCalendar() {
        let plan = ScheduleRequestPlanner.plan(
            targets: [target("4011", .basketball, "nba", "2026-11-18T02:00:00Z")],
            calendar: Self.tokyo, eligibleLeagues: Self.nbaEligible,
            datePolicy: { _, _ in .deviceLocal })
        #expect(plan.requests.map(\.date) == ["20261118"])
    }

    @Test func tomorrowEventUsesTomorrowDate() {
        let plan = ScheduleRequestPlanner.plan(
            targets: [target("4011", .basketball, "nba", "2026-11-19T19:00:00Z")],
            calendar: Self.newYork, eligibleLeagues: Self.nbaEligible)
        #expect(plan.requests.map(\.date) == ["20261119"])
    }

    @Test func nearEasternMidnightEmitsBoundedAdjacentDate() {
        // 23:30 EST Nov 17 (04:30Z Nov 18): within 2h before Eastern midnight.
        let plan = ScheduleRequestPlanner.plan(
            targets: [target("4011", .basketball, "nba", "2026-11-18T04:30:00Z")],
            calendar: Self.newYork, eligibleLeagues: Self.nbaEligible)
        #expect(plan.requests.map(\.date) == ["20261117", "20261118"])
        #expect(plan.requests.allSatisfy { $0.eventIDs == ["4011"] })
    }

    @Test func dstSpringForwardKeepsEasternSlateDates() {
        // 2026-03-08: 06:30Z = 01:30 EST, 07:30Z = 03:30 EDT (2:00 jump). Both Mar 8 Eastern.
        let early = ScheduleRequestPlanner.plan(
            targets: [target("4011", .basketball, "nba", "2026-03-08T06:30:00Z")],
            calendar: Self.newYork, eligibleLeagues: Self.nbaEligible)
        #expect(early.requests.map(\.date) == ["20260307", "20260308"])  // 01:30 is within 2h after midnight
        let late = ScheduleRequestPlanner.plan(
            targets: [target("4012", .basketball, "nba", "2026-03-08T07:30:00Z")],
            calendar: Self.newYork, eligibleLeagues: Self.nbaEligible)
        #expect(late.requests.map(\.date) == ["20260308"])
    }

    @Test func dstFallBackRepeatedHourStaysOnSameSlate() {
        // 2026-11-01: 05:30Z = 01:30 EDT (within 2h after midnight -> adjacent Oct 31 also planned);
        // 06:30Z = 01:30 EST, 2.5h after midnight -> Nov 1 only. Both primaries are Nov 1 Eastern.
        let first = ScheduleRequestPlanner.plan(
            targets: [target("4011", .basketball, "nba", "2026-11-01T05:30:00Z")],
            calendar: Self.newYork, eligibleLeagues: Self.nbaEligible)
        #expect(first.requests.map(\.date) == ["20261031", "20261101"])
        let second = ScheduleRequestPlanner.plan(
            targets: [target("4011", .basketball, "nba", "2026-11-01T06:30:00Z")],
            calendar: Self.newYork, eligibleLeagues: Self.nbaEligible)
        #expect(second.requests.map(\.date) == ["20261101"])
    }

    // MARK: - URL shape invariants and discovery snapshot

    @Test func plannedURLsAreSingleDateSiteScoreboardsWithLimit500() {
        let eligible: Set<ScoreboardLeagueKey> = [
            ScoreboardLeagueKey(sport: .basketball, slug: "nba"),
            ScoreboardLeagueKey(sport: .soccer, slug: "eng.1"),
            ScoreboardLeagueKey(sport: .football, slug: "nfl"),
        ]
        let plan = ScheduleRequestPlanner.plan(
            targets: [
                target("4011", .basketball, "nba", "2026-11-17T19:00:00Z"),
                target("7041", .soccer, "eng.1", "2026-11-17T20:00:00Z"),
                target("5011", .football, "nfl", "2026-11-18T04:30:00Z"),
            ],
            calendar: Self.newYork, eligibleLeagues: eligible)
        #expect(!plan.requests.isEmpty)
        for request in plan.requests {
            let components = URLComponents(url: request.url, resolvingAgainstBaseURL: false)
            #expect(components?.scheme == "https")
            #expect(components?.host == "site.api.espn.com")
            #expect(components?.path == "/apis/site/v2/sports/\(request.sport.rawValue)/\(request.leagueSlug)/scoreboard")
            let items = components?.queryItems ?? []
            #expect(items.filter { $0.name == "dates" }.first?.value == request.date)
            #expect(request.date.unicodeScalars.count == 8)
            #expect(!request.date.contains("-"))  // never a date range
            #expect(items.filter { $0.name == "limit" }.first?.value == "500")
            #expect(!items.contains { $0.name == "sport" || $0.name == "league" })
        }
    }

    @Test func discoveryURLSetIsUnchanged() {
        let urls = LeagueCatalog.defaultQueries.flatMap {
            ScheduleRequestBuilder.urls(for: $0, now: Self.noon, calendar: Self.newYork).map(\.absoluteString)
        }
        let range = "20261116-20261119"
        let header = "https://site.web.api.espn.com/apis/v2/scoreboard/header"
        #expect(urls == [
            "\(header)?sport=soccer&dates=\(range)&limit=500",
            "\(header)?sport=hockey&dates=\(range)&limit=500",
            "\(header)?sport=baseball&dates=\(range)&limit=500",
            "\(header)?sport=mma&dates=\(range)&limit=500",
            "\(header)?sport=football&league=nfl&dates=\(range)&limit=500",
            "https://site.api.espn.com/apis/site/v2/sports/football/college-football/scoreboard?dates=20261117&limit=500",
            "https://site.api.espn.com/apis/site/v2/sports/football/college-football/scoreboard?dates=20261118&limit=500",
            "\(header)?sport=basketball&league=nba&dates=\(range)&limit=500",
            "\(header)?sport=basketball&league=wnba&dates=\(range)&limit=500",
            "\(header)?sport=basketball&league=mens-college-basketball&dates=\(range)&groups=50&limit=500",
            "\(header)?sport=basketball&league=womens-college-basketball&dates=\(range)&groups=50&limit=500",
            "\(header)?sport=tennis&dates=20261117&limit=500",
            "\(header)?sport=tennis&dates=20261118&limit=500",
        ])
    }

    @Test func catalogDatePoliciesAreExplicitPerLeague() {
        #expect(LeagueCatalog.scoreboardDatePolicy(sport: .football, slug: "college-football") == .eastern)
        #expect(LeagueCatalog.scoreboardDatePolicy(sport: .basketball, slug: "nba") == .eastern)
        #expect(LeagueCatalog.scoreboardDatePolicy(sport: .basketball, slug: "mens-college-basketball") == .eastern)
        #expect(LeagueCatalog.scoreboardDatePolicy(sport: .soccer, slug: "eng.1") == .utc)
        #expect(LeagueCatalog.scoreboardDatePolicy(sport: .tennis, slug: "atp") == .utc)
        // #16: exact eligible set is pinned literally in LeagueCatalogTests; here the
        // count + full soccer presence pin (any extra key breaks the count, any missing
        // key breaks presence) plus the cohort `.eastern` policies.
        #expect(LeagueCatalog.siteScoreboardEligibleLeagues.count == 53)
        #expect(LeagueCatalog.siteScoreboardEligibleLeagues.filter { $0.sport == .soccer }.count == 43)
        for slug in Self.soccerUTCSlugs + Self.soccerEasternCohortSlugs {
            #expect(LeagueCatalog.siteScoreboardEligibleLeagues.contains(ScoreboardLeagueKey(sport: .soccer, slug: slug)), "\(slug) eligible")
        }
        for slug in Self.soccerEasternCohortSlugs {
            #expect(LeagueCatalog.scoreboardDatePolicy(sport: .soccer, slug: slug) == .eastern, "\(slug) .eastern (#16 cohort)")
        }
    }

    // MARK: - NCAAM pilot (#08)

    /// #08: men's college basketball is default-eligible after the #02 evidence (site first on
    /// 143/143 matched post-start scores). Two games on one Eastern slate share one site request
    /// with the exact single-date `groups=50&limit=500` URL; the fallback stays the original
    /// header poll query.
    @Test func mensCollegeBasketballIsDefaultEligibleWithGroups50() {
        let plan = ScheduleRequestPlanner.plan(
            targets: [
                target("401925879", .basketball, "mens-college-basketball", "2026-11-18T00:30:00Z"),  // Nov 17 19:30 EST
                target("401906851", .basketball, "mens-college-basketball", "2026-11-18T01:30:00Z"),  // Nov 17 20:30 EST
            ],
            calendar: Self.newYork)
        #expect(plan.requests.count == 1)
        #expect(plan.requests[0].eventIDs == ["401906851", "401925879"])
        #expect(plan.requests[0].date == "20261117")
        #expect(
            plan.requests[0].url.absoluteString
                == "https://site.api.espn.com/apis/site/v2/sports/basketball/mens-college-basketball/scoreboard?dates=20261117&groups=50&limit=500")
        let fallback = plan.fallbackQueriesByEventID["401925879"]
        #expect(fallback == LeagueCatalog.pollQuery(sport: .basketball, leagueSlug: "mens-college-basketball"))
        #expect(fallback?.endpoint == .header && fallback?.dates == .range && fallback?.groups == "50")
    }

    /// #09: women's college basketball joins the default-eligible set with `groups=50` on the
    /// site URL; the fallback stays the original header poll query (also `groups=50`).
    @Test func womensCollegeBasketballIsDefaultEligibleWithGroups50() {
        let plan = ScheduleRequestPlanner.plan(
            targets: [target("4019", .basketball, "womens-college-basketball", "2026-11-17T19:00:00Z")],
            calendar: Self.newYork)
        #expect(plan.requests.count == 1)
        #expect(
            plan.requests.first?.url.absoluteString
                == "https://site.api.espn.com/apis/site/v2/sports/basketball/womens-college-basketball/scoreboard?dates=20261117&groups=50&limit=500")
        let fallback = plan.fallbackQueriesByEventID["4019"]
        #expect(fallback == LeagueCatalog.pollQuery(sport: .basketball, leagueSlug: "womens-college-basketball"))
        #expect(fallback?.endpoint == .header && fallback?.groups == "50")
    }

    // MARK: - #09 league rollout

    /// #09 enabled slugs, spelled exactly as in `LeagueCatalog.defaultQueries` or the recorded
    /// fixture league entries (`header-hockey-discovery.json`, `personalized-baseball-offseason.json`).
    /// The 02:00Z start is 21:00 EST the previous evening: one request on the preceding Eastern
    /// slate (20261117), which also pins `.eastern` for hockey/baseball (UTC would say 20261118).
    private struct RolloutLeague {
        var sport: Sport
        var slug: String
        var expectedURL: String
    }

    private static let rolloutLeagues: [RolloutLeague] = [
        RolloutLeague(sport: .football, slug: "college-football", expectedURL: "https://site.api.espn.com/apis/site/v2/sports/football/college-football/scoreboard?dates=20261117&limit=500"),
        RolloutLeague(sport: .football, slug: "nfl", expectedURL: "https://site.api.espn.com/apis/site/v2/sports/football/nfl/scoreboard?dates=20261117&limit=500"),
        RolloutLeague(sport: .basketball, slug: "nba", expectedURL: "https://site.api.espn.com/apis/site/v2/sports/basketball/nba/scoreboard?dates=20261117&limit=500"),
        RolloutLeague(sport: .basketball, slug: "wnba", expectedURL: "https://site.api.espn.com/apis/site/v2/sports/basketball/wnba/scoreboard?dates=20261117&limit=500"),
        RolloutLeague(sport: .basketball, slug: "mens-college-basketball", expectedURL: "https://site.api.espn.com/apis/site/v2/sports/basketball/mens-college-basketball/scoreboard?dates=20261117&groups=50&limit=500"),
        RolloutLeague(sport: .basketball, slug: "womens-college-basketball", expectedURL: "https://site.api.espn.com/apis/site/v2/sports/basketball/womens-college-basketball/scoreboard?dates=20261117&groups=50&limit=500"),
        RolloutLeague(sport: .hockey, slug: "nhl", expectedURL: "https://site.api.espn.com/apis/site/v2/sports/hockey/nhl/scoreboard?dates=20261117&limit=500"),
        RolloutLeague(sport: .hockey, slug: "mens-college-hockey", expectedURL: "https://site.api.espn.com/apis/site/v2/sports/hockey/mens-college-hockey/scoreboard?dates=20261117&limit=500"),
        RolloutLeague(sport: .hockey, slug: "womens-college-hockey", expectedURL: "https://site.api.espn.com/apis/site/v2/sports/hockey/womens-college-hockey/scoreboard?dates=20261117&limit=500"),
        RolloutLeague(sport: .baseball, slug: "mlb", expectedURL: "https://site.api.espn.com/apis/site/v2/sports/baseball/mlb/scoreboard?dates=20261117&limit=500"),
    ]

    /// #09 route table: under DEFAULT eligibility every enabled slug plans exactly one
    /// single-date site request with the exact URL (NCAA basketball carries `groups=50`, all
    /// others do not), and every target's fallback stays its original `pollQuery`.
    @Test func everyRolloutLeaguePlansExactSiteURLByDefault() {
        for league in Self.rolloutLeagues {
            let plan = ScheduleRequestPlanner.plan(
                targets: [target("9001", league.sport, league.slug, "2026-11-18T02:00:00Z")],
                calendar: Self.newYork)
            #expect(plan.requests.count == 1, "\(league.sport.rawValue)/\(league.slug)")
            #expect(plan.requests.first?.date == "20261117", "\(league.slug) Eastern slate")
            #expect(plan.requests.first?.url.absoluteString == league.expectedURL, "\(league.slug) URL")
            #expect(
                plan.fallbackQueriesByEventID["9001"]
                    == LeagueCatalog.pollQuery(sport: league.sport, leagueSlug: league.slug),
                "\(league.slug) fallback")
        }
    }

    /// #09 independent revert: removing one key from the eligible set sends only that league
    /// back to its original poll query; a peer league keeps planning onto the site endpoint.
    @Test func removingOneRolloutKeyRevertsOnlyThatLeague() {
        for league in Self.rolloutLeagues {
            let key = ScoreboardLeagueKey(sport: league.sport, slug: league.slug)
            let eligible = LeagueCatalog.siteScoreboardEligibleLeagues.subtracting([key])
            // Control peer: NBA, except when NBA itself is the reverted league (then NFL).
            let peerSlug = league.slug == "nba" ? "nfl" : "nba"
            let peerSport: Sport = league.slug == "nba" ? .football : .basketball
            let plan = ScheduleRequestPlanner.plan(
                targets: [
                    target("9001", league.sport, league.slug, "2026-11-18T02:00:00Z"),
                    target("9002", peerSport, peerSlug, "2026-11-18T02:00:00Z"),
                ],
                calendar: Self.newYork, eligibleLeagues: eligible)
            #expect(plan.requests.count == 1, "\(league.slug) reverted")
            #expect(plan.requests.first?.leagueSlug == peerSlug, "\(league.slug) peer stays site")
            #expect(
                plan.fallbackQueriesByEventID["9001"]
                    == LeagueCatalog.pollQuery(sport: league.sport, leagueSlug: league.slug),
                "\(league.slug) fallback restored")
        }
    }

    /// #09 negative controls (literal evidence IDs): Wimbledon (event 188-2026, nested
    /// groupings — 65 header matches vs zero generic site matches in the #09 evidence) and
    /// UFC 600061401 (generic site returns the wrong fighters) must NEVER plan site requests,
    /// even when a caller injects them as eligible. Both stay on their header poll paths.
    @Test func wimbledonAndUFCNeverPlanSiteEvenWhenInjectedEligible() {
        let eligible: Set<ScoreboardLeagueKey> = [
            ScoreboardLeagueKey(sport: .tennis, slug: "atp"),
            ScoreboardLeagueKey(sport: .mma, slug: "ufc"),
        ]
        let plan = ScheduleRequestPlanner.plan(
            targets: [
                target("188-2026", .tennis, "atp", "2026-11-17T15:00:00Z"),
                target("600061401", .mma, "ufc", "2026-11-18T03:00:00Z"),
            ],
            calendar: Self.newYork, eligibleLeagues: eligible)
        #expect(plan.requests.isEmpty)
        #expect(plan.fallbackQueriesByEventID["188-2026"] == LeagueQuery(sport: .tennis, leagueSlug: nil, endpoint: .header, dates: .perDay))
        #expect(plan.fallbackQueriesByEventID["600061401"] == LeagueQuery(sport: .mma, leagueSlug: "ufc", endpoint: .header, dates: .range))
        // And under default eligibility neither is eligible either (set pin covers the catalog).
        let defaultPlan = ScheduleRequestPlanner.plan(
            targets: [target("188-2026", .tennis, "atp", "2026-11-17T15:00:00Z")],
            calendar: Self.newYork)
        #expect(defaultPlan.requests.isEmpty)
    }

    // MARK: - #10 soccer rollout

    /// #10: `eng.1` (Premier League; slug provenance: the baseline/header fixtures) is
    /// default-eligible. A midday-UTC start plans exactly one single-date site request on
    /// the UTC date (soccer=.utc per #06) with no `groups` param; two games in the same
    /// competition/date deduplicate onto that one request (#03 Bradford pair shape), and
    /// the fallback stays the original header poll query.
    @Test func eng1IsDefaultEligibleOnUTCSlateWithOneDedupedRequest() {
        let plan = ScheduleRequestPlanner.plan(
            targets: [
                target("401932185", .soccer, "eng.1", "2026-12-15T19:00:00Z"),
                target("401932186", .soccer, "eng.1", "2026-12-15T19:00:00Z"),
            ],
            calendar: Self.newYork)
        #expect(plan.requests.count == 1)
        #expect(plan.requests[0].eventIDs == ["401932185", "401932186"])
        #expect(plan.requests[0].date == "20261215")
        #expect(
            plan.requests[0].url.absoluteString
                == "https://site.api.espn.com/apis/site/v2/sports/soccer/eng.1/scoreboard?dates=20261215&limit=500")
        #expect(!plan.requests[0].url.absoluteString.contains("groups="))
        let fallback = plan.fallbackQueriesByEventID["401932185"]
        #expect(fallback == LeagueCatalog.pollQuery(sport: .soccer, leagueSlug: "eng.1"))
        #expect(fallback?.endpoint == .header && fallback?.dates == .range)
    }

    /// #10 date policy pin: a 00:30Z start belongs to the NEW UTC date for `eng.1` (with the
    /// bounded adjacent previous date inside the 2h window), never the preceding US slate.
    /// The injected New York calendar must not move it (device timezone irrelevant).
    @Test func eng1EarlyUTCStartUsesUTCDateNotEasternSlate() {
        let plan = ScheduleRequestPlanner.plan(
            targets: [target("401932185", .soccer, "eng.1", "2026-12-15T00:30:00Z")],
            calendar: Self.tokyo)
        #expect(plan.requests.map(\.date) == ["20261214", "20261215"])
        #expect(plan.requests.last { $0.date == "20261215" }?.eventIDs == ["401932185"])
    }

    /// #16 rollout lists. UTC slugs: the four #10 slugs plus the 31 additional
    /// swept-and-passing slugs from Athena #06 (per-slug verdict table in the #16 odd
    /// doc). Cohort slugs: the 8 slate-date slugs enabled under `.eastern` (route (b)).
    static let soccerUTCSlugs = [
        "eng.1", "eng.league_cup", "esp.copa_del_rey", "col.copa",
        "arg.2", "arg.trofeo_de_la_campeones", "bel.1", "caf.champions", "caf.confed",
        "club.friendly", "eng.2", "eng.3", "eng.4", "eng.5", "eng.w.1", "esp.1", "esp.2",
        "esp.copa_de_la_reina", "fra.coupe_de_france", "fra.w.1", "ger.1", "ger.2", "gre.1",
        "ind.2", "ita.1", "ita.2", "ksa.1", "ned.1", "ned.2", "ned.w.1", "por.1", "rsa.1",
        "sco.1", "sco.2", "tur.1",
    ]
    static let soccerEasternCohortSlugs = ["aus.1", "aus.w.1", "crc.1", "hon.1", "jpn.1", "mex.w.1", "slv.1", "usa.1"]

    /// #10/#16 route table: under DEFAULT eligibility every enabled non-cohort soccer slug
    /// plans exactly one single-date site request on its UTC date with the exact URL
    /// (never `groups=`), and every target's fallback stays its original header
    /// `pollQuery` for that slug (the bounded-fallback catalog assertion for all slugs).
    /// Provenance: ticket-verified slugs (`esp.copa_del_rey` live-observed in #02; the
    /// four-competition sample in the 157-game compatibility verification) plus the
    /// Athena #06 sweep (#16) — eligibility keys match decoder-emitted slugs dynamically,
    /// so a slug with no live game is inert.
    @Test func everyEnabledSoccerLeaguePlansExactSiteURLByDefault() {
        for slug in Self.soccerUTCSlugs {
            let plan = ScheduleRequestPlanner.plan(
                targets: [target("7041", .soccer, slug, "2026-12-15T19:00:00Z")],
                calendar: Self.newYork)
            #expect(plan.requests.count == 1, "\(slug) plans site")
            #expect(plan.requests.first?.date == "20261215", "\(slug) UTC date")
            #expect(
                plan.requests.first?.url.absoluteString
                    == "https://site.api.espn.com/apis/site/v2/sports/soccer/\(slug)/scoreboard?dates=20261215&limit=500",
                "\(slug) URL")
            #expect(
                plan.fallbackQueriesByEventID["7041"]
                    == LeagueCatalog.pollQuery(sport: .soccer, leagueSlug: slug),
                "\(slug) fallback")
            #expect(LeagueCatalog.scoreboardDatePolicy(sport: .soccer, slug: slug) == .utc, "\(slug) .utc")
        }
    }

    /// #16 slate-date cohort (route (b)): the actual sweep kickoff instants (Athena sweep
    /// payloads, 2026-12-18) whose UTC date is the day AFTER the site slate file date.
    /// Under the `.utc` policy + strictly-inside-2h adjacency the planner would miss the
    /// 02:00Z/04:00Z instants (7 of 9 events); under the explicit `.eastern` cohort policy
    /// every sampled instant's planned dates include its site slate date (23:00 EST is
    /// within 2h of Eastern midnight, so aus.1/jpn.1 also plan the adjacent UTC date —
    /// bounded at two dates, as elsewhere). No other sport's policy changes: NBA/eng.1
    /// pins above are untouched.
    @Test func slateCohortSlugsPlanSiteSlateDateAtActualSweepInstants() {
        struct CohortCase { var slug: String; var eventID: String; var start: String; var expectedDates: [String] }
        let cases: [CohortCase] = [
            CohortCase(slug: "aus.1", eventID: "401892121", start: "2026-12-19T04:00:00Z", expectedDates: ["20261218", "20261219"]),
            CohortCase(slug: "aus.w.1", eventID: "401913217", start: "2026-12-20T02:00:00Z", expectedDates: ["20261219"]),
            CohortCase(slug: "crc.1", eventID: "401915248", start: "2026-12-20T02:00:00Z", expectedDates: ["20261219"]),
            CohortCase(slug: "hon.1", eventID: "401942478", start: "2026-12-20T00:00:00Z", expectedDates: ["20261219"]),
            CohortCase(slug: "jpn.1", eventID: "401877501", start: "2026-12-19T04:00:00Z", expectedDates: ["20261218", "20261219"]),
            CohortCase(slug: "mex.w.1", eventID: "401944637", start: "2026-12-19T02:00:00Z", expectedDates: ["20261218"]),
            CohortCase(slug: "slv.1", eventID: "401943428", start: "2026-12-20T01:30:00Z", expectedDates: ["20261219"]),
            CohortCase(slug: "usa.1", eventID: "401938809", start: "2026-12-19T02:00:00Z", expectedDates: ["20261218"]),
        ]
        for entry in cases {
            let plan = ScheduleRequestPlanner.plan(
                targets: [target(entry.eventID, .soccer, entry.slug, entry.start)],
                calendar: Self.newYork)
            #expect(plan.requests.map(\.date) == entry.expectedDates, "\(entry.slug) \(entry.eventID) dates")
            #expect(plan.requests.allSatisfy { $0.eventIDs == [entry.eventID] }, "\(entry.slug) covers event")
            #expect(LeagueCatalog.scoreboardDatePolicy(sport: .soccer, slug: entry.slug) == .eastern, "\(entry.slug) .eastern")
            #expect(plan.fallbackQueriesByEventID[entry.eventID] == LeagueCatalog.pollQuery(sport: .soccer, leagueSlug: entry.slug), "\(entry.slug) fallback")
        }
        // The second jpn.1 sweep event at the same instant dedupes with the first onto
        // the same two bounded requests.
        let jpnPair = ScheduleRequestPlanner.plan(
            targets: [
                target("401877501", .soccer, "jpn.1", "2026-12-19T04:00:00Z"),
                target("401877498", .soccer, "jpn.1", "2026-12-19T04:00:00Z"),
            ],
            calendar: Self.newYork)
        #expect(jpnPair.requests.map(\.date) == ["20261218", "20261219"])
        #expect(jpnPair.requests.allSatisfy { $0.eventIDs == ["401877498", "401877501"] })
        // Per-key rollback for a cohort slug: removing aus.1 reverts only aus.1 to its
        // header poll query; a peer cohort slug (jpn.1) keeps planning onto site.
        let rolledBack = LeagueCatalog.siteScoreboardEligibleLeagues.subtracting([ScoreboardLeagueKey(sport: .soccer, slug: "aus.1")])
        let rollback = ScheduleRequestPlanner.plan(
            targets: [
                target("401892121", .soccer, "aus.1", "2026-12-19T04:00:00Z"),
                target("401877501", .soccer, "jpn.1", "2026-12-19T04:00:00Z"),
            ],
            calendar: Self.newYork, eligibleLeagues: rolledBack)
        #expect(rollback.requests.allSatisfy { $0.leagueSlug == "jpn.1" })
        #expect(rollback.fallbackQueriesByEventID["401892121"] == LeagueCatalog.pollQuery(sport: .soccer, leagueSlug: "aus.1"))
    }

    /// #16 negative controls: every excluded-unproven soccer slug never plans site under
    /// default eligibility (planner seam) and keeps exactly its header poll query —
    /// no wildcard. (`mex.1` has in-repo evidence but was NOT swept, `gua.1` was
    /// pilot-sampled without a Swift sweep: both unproven, see the #16 odd doc.)
    @Test func excludedSoccerSlugsNeverPlanSiteByDefault() {
        for slug in ["concacaf.nations.league", "uefa.nations", "fifa.friendly", "uefa.champions_league", "usa.usl.1", "mex.1", "gua.1"] {
            let plan = ScheduleRequestPlanner.plan(
                targets: [target("7041", .soccer, slug, "2026-12-15T19:00:00Z")],
                calendar: Self.newYork)
            #expect(plan.requests.isEmpty, "\(slug) must not plan site by default")
            #expect(plan.fallbackQueriesByEventID["7041"] == LeagueCatalog.pollQuery(sport: .soccer, leagueSlug: slug), "\(slug) fallback")
            #expect(!LeagueCatalog.siteScoreboardEligibleLeagues.contains(ScoreboardLeagueKey(sport: .soccer, slug: slug)), "\(slug) not eligible")
        }
    }

    /// #10 same-slug dedup for a newly enabled league: the two ticket shootout events share
    /// one `esp.copa_del_rey` site request for their competition/date.
    @Test func copaDelReyPairSharesOneDedupedSiteRequestByDefault() {
        let plan = ScheduleRequestPlanner.plan(
            targets: [
                target("401938072", .soccer, "esp.copa_del_rey", "2026-12-16T19:00:00Z"),
                target("401938087", .soccer, "esp.copa_del_rey", "2026-12-16T19:00:00Z"),
            ],
            calendar: Self.newYork)
        #expect(plan.requests.count == 1)
        #expect(plan.requests[0].eventIDs == ["401938072", "401938087"])
        #expect(
            plan.requests[0].url.absoluteString
                == "https://site.api.espn.com/apis/site/v2/sports/soccer/esp.copa_del_rey/scoreboard?dates=20261216&limit=500")
    }

    /// #10 unverified-slug control: a soccer slug outside the eligible set (here
    /// `uefa.champions_league`) never plans site under default eligibility and stays on its
    /// coherent original header poll query — no wildcard. In a mixed poll the eligible
    /// `eng.1` and `esp.copa_del_rey` targets both plan site (two requests) while the
    /// unverified target keeps only its header fallback mapping.
    @Test func unverifiedSoccerSlugsStayOffSiteByDefault() {
        for slug in ["uefa.champions_league"] {
            let plan = ScheduleRequestPlanner.plan(
                targets: [target("7041", .soccer, slug, "2026-12-15T19:00:00Z")],
                calendar: Self.newYork)
            #expect(plan.requests.isEmpty, "\(slug) must not plan site by default")
            let fallback = plan.fallbackQueriesByEventID["7041"]
            #expect(fallback == LeagueCatalog.pollQuery(sport: .soccer, leagueSlug: slug), "\(slug) fallback")
            #expect(fallback?.endpoint == .header && fallback?.dates == .range, "\(slug) header fallback")
            #expect(!LeagueCatalog.siteScoreboardEligibleLeagues.contains(ScoreboardLeagueKey(sport: .soccer, slug: slug)))
        }
        let mixed = ScheduleRequestPlanner.plan(
            targets: [
                target("401932185", .soccer, "eng.1", "2026-12-15T19:00:00Z"),
                target("401938072", .soccer, "esp.copa_del_rey", "2026-12-15T19:00:00Z"),
                target("7041", .soccer, "uefa.champions_league", "2026-12-15T19:00:00Z"),
            ],
            calendar: Self.newYork)
        #expect(mixed.requests.count == 2)
        #expect(Set(mixed.requests.map(\.leagueSlug)) == ["eng.1", "esp.copa_del_rey"])
        // Site-planned targets still carry their original poll query as the fallback mapping.
        #expect(mixed.fallbackQueriesByEventID["401938072"] == LeagueCatalog.pollQuery(sport: .soccer, leagueSlug: "esp.copa_del_rey"))
        #expect(mixed.fallbackQueriesByEventID["7041"] == LeagueCatalog.pollQuery(sport: .soccer, leagueSlug: "uefa.champions_league"))
    }

    /// #10 rollback at the planner seam: removing the `eng.1` key reverts only that league
    /// to its original header poll query; a peer league (NBA) keeps planning onto site.
    @Test func removingEng1FromEligibilityRevertsOnlyEng1() {
        let eligible = LeagueCatalog.siteScoreboardEligibleLeagues
            .subtracting([ScoreboardLeagueKey(sport: .soccer, slug: "eng.1")])
        let plan = ScheduleRequestPlanner.plan(
            targets: [
                target("401932185", .soccer, "eng.1", "2026-12-15T19:00:00Z"),
                target("4011", .basketball, "nba", "2026-12-15T19:00:00Z"),
            ],
            calendar: Self.newYork, eligibleLeagues: eligible)
        #expect(plan.requests.count == 1)
        #expect(plan.requests.first?.leagueSlug == "nba")
        #expect(plan.fallbackQueriesByEventID["401932185"] == LeagueCatalog.pollQuery(sport: .soccer, leagueSlug: "eng.1"))
        // Same one-key rollback for a newly enabled soccer league: `esp.copa_del_rey` off,
        // `eng.1` (peer) stays on site.
        let copaRolledBack = LeagueCatalog.siteScoreboardEligibleLeagues
            .subtracting([ScoreboardLeagueKey(sport: .soccer, slug: "esp.copa_del_rey")])
        let copaPlan = ScheduleRequestPlanner.plan(
            targets: [
                target("401938072", .soccer, "esp.copa_del_rey", "2026-12-16T19:00:00Z"),
                target("401932185", .soccer, "eng.1", "2026-12-16T19:00:00Z"),
            ],
            calendar: Self.newYork, eligibleLeagues: copaRolledBack)
        #expect(copaPlan.requests.count == 1)
        #expect(copaPlan.requests.first?.leagueSlug == "eng.1")
        #expect(copaPlan.fallbackQueriesByEventID["401938072"] == LeagueCatalog.pollQuery(sport: .soccer, leagueSlug: "esp.copa_del_rey"))
    }

    /// #08 rollback at the planner seam: without the men's-college-basketball key the plan emits
    /// no site request and every target keeps the original header poll query.
    @Test func removingMensCollegeBasketballFromEligibilityRestoresHeaderFallback() {
        let rolledBack: Set<ScoreboardLeagueKey> = [ScoreboardLeagueKey(sport: .football, slug: "college-football")]
        let plan = ScheduleRequestPlanner.plan(
            targets: [target("401925879", .basketball, "mens-college-basketball", "2026-11-18T00:30:00Z")],
            calendar: Self.newYork, eligibleLeagues: rolledBack)
        #expect(plan.requests.isEmpty)
        #expect(
            plan.fallbackQueriesByEventID["401925879"]
                == LeagueCatalog.pollQuery(sport: .basketball, leagueSlug: "mens-college-basketball"))
    }
}

