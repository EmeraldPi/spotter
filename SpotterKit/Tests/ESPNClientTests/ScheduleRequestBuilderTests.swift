import Foundation
import SpotterModels
import Testing

@testable import ESPNClient

@Suite struct ScheduleRequestBuilderTests {
    static func calendar(_ id: String) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: id)!
        return calendar
    }

    static let newYork = calendar("America/New_York")
    /// 2026-11-17 12:00 America/New_York
    static let noon = Date(timeIntervalSince1970: 1_794_934_800)

    static func strings(_ query: LeagueQuery, now: Date = noon, calendar: Calendar = newYork) -> [String] {
        ScheduleRequestBuilder.urls(for: query, now: now, calendar: calendar).map(\.absoluteString)
    }

    @Test func headerRangeURL() {
        let query = LeagueQuery(sport: .basketball, leagueSlug: "nba")
        #expect(
            Self.strings(query) == [
                "https://site.web.api.espn.com/apis/v2/scoreboard/header?sport=basketball&league=nba&dates=20261116-20261119&limit=500"
            ])
    }

    @Test func discoveryURLHasNoLeague() {
        let url = Self.strings(LeagueQuery(sport: .soccer, leagueSlug: nil))[0]
        #expect(!url.contains("league="))
        #expect(url.contains("sport=soccer"))
    }

    @Test func collegeBasketballAddsGroups50() {
        let url = Self.strings(LeagueCatalog.pollQuery(for: League(
            id: "basketball/mens-college-basketball", sport: .basketball, slug: "mens-college-basketball",
            name: "NCAA", abbreviation: "NCAAM")))[0]
        #expect(url.contains("groups=50"))
    }

    @Test func nonBasketballNeverHasGroups() {
        for query in LeagueCatalog.defaultQueries where query.sport != .basketball {
            #expect(query.groups == nil)
            for url in Self.strings(query) { #expect(!url.contains("groups=")) }
        }
    }

    @Test func groupsIgnoredForNonBasketball() {
        let football = LeagueQuery(sport: .football, leagueSlug: "nfl", groups: "50")
        for url in Self.strings(football) { #expect(!url.contains("groups=")) }
        let cfb = LeagueQuery(
            sport: .football, leagueSlug: "college-football", endpoint: .siteScoreboard, dates: .perDay, groups: "50")
        for url in Self.strings(cfb) { #expect(!url.contains("groups=")) }
    }

    @Test func perDayProducesTodayAndTomorrow() {
        let tennis = Self.strings(LeagueQuery(sport: .tennis, leagueSlug: nil, dates: .perDay))
        #expect(tennis.count == 2)
        #expect(tennis[0].contains("dates=20261117"))
        #expect(tennis[1].contains("dates=20261118"))

        let cfb = Self.strings(LeagueQuery(
            sport: .football, leagueSlug: "college-football", endpoint: .siteScoreboard, dates: .perDay))
        #expect(
            cfb == [
                "https://site.api.espn.com/apis/site/v2/sports/football/college-football/scoreboard?dates=20261117&limit=500",
                "https://site.api.espn.com/apis/site/v2/sports/football/college-football/scoreboard?dates=20261118&limit=500",
            ])
    }

    @Test func personalizedURLIsOneRange() {
        let expected = { (sport: String) in
            ["https://site.api.espn.com/apis/personalized/v2/scoreboard/header?sport=\(sport)&dates=20261116-20261119&limit=500"]
        }
        #expect(Self.strings(LeagueQuery(sport: .soccer, leagueSlug: nil, endpoint: .personalized)) == expected("soccer"))
        // `.perDay` can never produce two personalized URLs.
        #expect(
            Self.strings(LeagueQuery(sport: .tennis, leagueSlug: nil, endpoint: .personalized, dates: .perDay))
                == expected("tennis"))
    }

    @Test func personalizedWithSlugBuildsNothing() {
        #expect(Self.strings(LeagueQuery(sport: .soccer, leagueSlug: "eng.1", endpoint: .personalized)).isEmpty)
        #expect(
            Self.strings(LeagueQuery(sport: .tennis, leagueSlug: "atp", endpoint: .personalized, dates: .perDay)).isEmpty)
    }

    @Test func usesDeviceTimeZoneForDates() {
        let instant = Date(timeIntervalSince1970: 1_794_889_800)  // 2026-11-17T04:30:00Z
        let query = LeagueQuery(sport: .basketball, leagueSlug: "nba")
        #expect(Self.strings(query, now: instant, calendar: Self.newYork)[0].contains("dates=20261115-20261118"))
        #expect(
            Self.strings(query, now: instant, calendar: Self.calendar("Asia/Tokyo"))[0]
                .contains("dates=20261116-20261119"))
    }
}
