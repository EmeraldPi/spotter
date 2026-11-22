import Foundation
import SpotterModels
import Testing
@testable import Spotter

/// Helpers only (poll eligibility and text); these tests do not prove rendering.
@MainActor @Suite struct GhostGuardTests {
    /// 2026-11-21 12:00 UTC, an explicit fixture instant.
    private let kickoff = Date(timeIntervalSince1970: 1_795_262_400)
    private let utc = TimeZone(secondsFromGMT: 0)!
    private let posix = Locale(identifier: "en_US_POSIX")

    private func game(
        _ sport: Sport, slug: String, state: GameState, start: Date, id: String? = nil, short: String = "PEN",
        detail: String = "Penalties"
    ) -> Game {
        let league = League(id: "\(sport.rawValue)/\(slug)", sport: sport, slug: slug, name: slug, abbreviation: slug)
        func competitor(_ abbr: String, home: Bool) -> Competitor {
            Competitor(
                key: TeamKey(leagueID: league.id, teamID: abbr), displayName: abbr, shortName: abbr, abbreviation: abbr,
                location: nil, colorHex: nil, alternateColorHex: nil, logoURL: nil, logoDarkURL: nil, score: "2",
                isHome: home)
        }
        return Game(
            id: id ?? "\(slug)-\(state)", league: league, startDate: start, name: "Away at Home", shortName: "AWY @ HME",
            status: GameStatus(state: state, shortDetail: short, detail: detail),
            away: competitor("AWY", home: false), home: competitor("HME", home: true), broadcasts: [])
    }

    @Test func expiredGameIsNotPollEligible() {
        let soccer = game(.soccer, slug: "eng.1", state: .live, start: kickoff)
        let mma = game(.mma, slug: "ufc", state: .live, start: kickoff)

        let cutoff = kickoff.addingTimeInterval(4 * 3600)
        let beforeCutoff = ScheduleStore.pollLeagues(in: [soccer], now: cutoff.addingTimeInterval(-1))
        #expect(beforeCutoff.map(\.id) == [soccer.league.id])
        #expect(ScheduleStore.pollLeagues(in: [soccer], now: cutoff).isEmpty)

        // A UFC card whose main event runs 7.5 h after the prelim start stays eligible.
        let late = kickoff.addingTimeInterval(7.5 * 3600)
        #expect(ScheduleStore.pollLeagues(in: [soccer, mma], now: late).map(\.id) == [mma.league.id])
        #expect(ScheduleStore.pollLeagues(in: [mma], now: kickoff.addingTimeInterval(9 * 3600)).isEmpty)
    }

    @Test func scheduledPollRuleUnchanged() {
        let soon = game(.basketball, slug: "nba", state: .scheduled, start: kickoff.addingTimeInterval(14 * 60), id: "soon")
        let far = game(.basketball, slug: "wnba", state: .scheduled, start: kickoff.addingTimeInterval(16 * 60), id: "far")
        let recent = game(.hockey, slug: "nhl", state: .scheduled, start: kickoff.addingTimeInterval(-5 * 3600), id: "recent")
        let stale = game(.baseball, slug: "mlb", state: .scheduled, start: kickoff.addingTimeInterval(-7 * 3600), id: "stale")
        let final = game(.football, slug: "nfl", state: .final, start: kickoff, id: "final")
        let leagues = ScheduleStore.pollLeagues(in: [soon, far, recent, stale, final], now: kickoff)
        #expect(Set(leagues.map(\.id)) == [soon.league.id, recent.league.id])
    }

    @Test func expiredDetailHidden() {
        let ghost = game(.soccer, slug: "eng.1", state: .live, start: kickoff)
        let expired = kickoff.addingTimeInterval(4 * 3600)

        #expect(ghost.liveDetailText(at: expired, abbreviated: true) == "")
        #expect(ghost.liveDetailText(at: expired, abbreviated: false) == "")

        let summary = ghost.accessibilitySummary(at: expired)
        #expect(summary.contains("AWY 2"))
        #expect(summary.contains("HME 2"))
        #expect(!summary.localizedStandardContains("live"))
        #expect(!summary.contains("Penalties"))

        let overlay = MultiviewScoreOverlay.text(game: ghost, now: expired, timeZone: utc, locale: posix)
        #expect(overlay == "AWY 2 – HME 2")
        #expect(!overlay.contains("PEN"))
        #expect(ghost.showsScore)  // cached scores stay
        #expect(ghost.status.state == .live)  // never rewritten
    }

    @Test func validLiveDetailUnchanged() {
        let live = game(.soccer, slug: "eng.1", state: .live, start: kickoff)
        let inside = kickoff.addingTimeInterval(4 * 3600 - 1)

        #expect(live.liveDetailText(at: inside, abbreviated: true) == "PEN")
        #expect(live.liveDetailText(at: inside, abbreviated: false) == "Penalties")
        #expect(live.accessibilitySummary(at: inside) == "AWY 2, HME 2, live, Penalties")
        #expect(
            MultiviewScoreOverlay.text(game: live, now: inside, timeZone: utc, locale: posix)
                == "AWY 2 – HME 2 · PEN")

        // Final and scheduled games are untouched by the guard, at any age.
        let final = game(.soccer, slug: "eng.1", state: .final, start: kickoff, short: "FT", detail: "Full Time")
        let late = kickoff.addingTimeInterval(100 * 3600)
        #expect(final.liveDetailText(at: late, abbreviated: true) == "FT")
        #expect(final.accessibilitySummary(at: late) == "AWY 2, HME 2, Full Time")
        #expect(MultiviewScoreOverlay.text(game: final, now: late, timeZone: utc, locale: posix) == "AWY 2 – HME 2 · FT")
    }
}
