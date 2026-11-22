import Foundation
import SpotterModels
import Testing
@testable import Spotter

@MainActor @Suite struct MultiviewScoreOverlayTests {
    private let utc = TimeZone(secondsFromGMT: 0)!
    private let posix = Locale(identifier: "en_US_POSIX")
    /// 2026-11-20 19:30:00 UTC.
    private let start = Date(timeIntervalSince1970: 1_795_289_400)

    private func competitor(_ abbr: String, score: String?, home: Bool) -> Competitor {
        Competitor(
            key: TeamKey(leagueID: "nba", teamID: abbr), displayName: abbr, shortName: abbr, abbreviation: abbr,
            location: nil, colorHex: nil, alternateColorHex: nil, logoURL: nil, logoDarkURL: nil, score: score,
            isHome: home)
    }

    private func game(
        _ state: GameState, short: String = "", away: String? = nil, home: String? = nil
    ) -> Game {
        Game(
            id: "g1", league: League(id: "basketball/nba", sport: .basketball, slug: "nba", name: "NBA", abbreviation: "NBA"), startDate: start, name: "Away at Home", shortName: "AWY @ HME",
            status: GameStatus(state: state, shortDetail: short, detail: short),
            away: competitor("AWY", score: away, home: false), home: competitor("HME", score: home, home: true),
            broadcasts: [])
    }

    private func text(_ game: Game?, zone: TimeZone? = nil) -> String {
        // Explicit fixture instant one hour into the game (never wall time).
        MultiviewScoreOverlay.text(game: game, now: start.addingTimeInterval(3600), timeZone: zone ?? utc, locale: posix)
    }

    @Test func nilGameIsLiveChannel() {
        #expect(text(nil) == "Live channel")
    }

    @Test func missingScoresShowDashNeverZero() {
        let label = text(game(.live, short: "1st Qtr"))
        #expect(label == "AWY — – HME — · 1st Qtr")
        #expect(!label.contains("0"))
    }

    @Test func liveKeepsStringScoresAndStatus() {
        #expect(text(game(.live, short: "Q3 4:12", away: "88", home: "82")) == "AWY 88 – HME 82 · Q3 4:12")
    }

    @Test func finalKeepsStringScoresAndStatus() {
        #expect(text(game(.final, short: "Final", away: "101", home: "99")) == "AWY 101 – HME 99 · Final")
    }

    @Test func partialScoreKeepsPresentSideOnly() {
        #expect(text(game(.live, short: "1st", away: "3", home: nil)) == "AWY 3 – HME — · 1st")
    }

    @Test func scheduledShowsLocalStartTime() {
        let label = text(game(.scheduled))
        #expect(label.hasPrefix("AWY at HME · 7:30"))
        #expect(label.contains("PM"))
    }

    @Test func scheduledConvertsToTheGivenTimeZone() {
        let tokyo = TimeZone(identifier: "Asia/Tokyo")!  // UTC+9 → 4:30 AM next day
        let label = text(game(.scheduled), zone: tokyo)
        #expect(label.hasPrefix("AWY at HME · 4:30"))
        #expect(label.contains("AM"))
    }
}
