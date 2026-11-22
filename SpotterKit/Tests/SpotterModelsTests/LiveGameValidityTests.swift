import Foundation
import Testing
@testable import SpotterModels

@Suite struct LiveGameValidityTests {
    /// 2026-11-21 12:00 UTC, an explicit fixture instant (never wall time).
    static let start = Date(timeIntervalSince1970: 1_795_262_400)

    static let windows: [(sport: Sport, hours: Double)] = [
        (.soccer, 4), (.basketball, 5), (.baseball, 6), (.football, 6), (.hockey, 6), (.tennis, 8), (.mma, 9),
    ]

    static func game(_ sport: Sport, state: GameState = .live, start: Date = start) -> Game {
        let league = League(id: "\(sport.rawValue)/x", sport: sport, slug: "x", name: "X", abbreviation: "X")
        func competitor(_ id: String, home: Bool) -> Competitor {
            Competitor(
                key: TeamKey(leagueID: league.id, teamID: id), displayName: id, shortName: id, abbreviation: id,
                location: nil, colorHex: nil, alternateColorHex: nil, logoURL: nil, logoDarkURL: nil, score: "1",
                isHome: home)
        }
        return Game(
            id: "g-\(sport.rawValue)", league: league, startDate: start, name: "A at B", shortName: "A @ B",
            status: GameStatus(state: state, shortDetail: "PEN", detail: "Penalties"),
            away: competitor("A", home: false), home: competitor("B", home: true), broadcasts: [])
    }

    @Test(arguments: windows)
    func maximumAgePinned(sport: Sport, hours: Double) {
        #expect(LiveGameValidity.maximumAge(for: sport) == .seconds(Int(hours * 3600)))
    }

    @Test func everySportHasAWindow() {
        #expect(Set(Self.windows.map(\.sport)) == Set(Sport.allCases))
    }

    @Test(arguments: windows)
    func cutoffIsExclusive(sport: Sport, hours: Double) {
        let game = Self.game(sport)
        let cutoff = game.startDate.addingTimeInterval(hours * 3600)
        #expect(game.isLive(at: cutoff.addingTimeInterval(-1)))
        #expect(!game.isLive(at: cutoff))
        #expect(!game.isLive(at: cutoff.addingTimeInterval(1)))
        #expect(LiveGameValidity.isLive(game, at: cutoff.addingTimeInterval(-1)))
        #expect(!LiveGameValidity.isLive(game, at: cutoff))
        #expect(game.status.state == .live)  // interpretation only, cached state untouched
    }

    @Test(arguments: [GameState.scheduled, .final, .unknown])
    func nonLiveStatesNeverPromoted(state: GameState) {
        for entry in Self.windows {
            #expect(!Self.game(entry.sport, state: state).isLive(at: Self.start))
        }
    }

    @Test func futureStartRawLiveUnchanged() {
        let game = Self.game(.soccer, start: Self.start.addingTimeInterval(3600))
        #expect(game.isLive(at: Self.start))
    }

    @Test func mmaMainEventStillLiveSevenAndHalfHoursAfterPrelims() {
        #expect(Self.game(.mma).isLive(at: Self.start.addingTimeInterval(7.5 * 3600)))
    }

    @Test func lateTennisMatchStillLiveSevenHoursAfterListedStart() {
        #expect(Self.game(.tennis).isLive(at: Self.start.addingTimeInterval(7 * 3600)))
    }

    @Test func evaluationDoesNotMutate() throws {
        let game = Self.game(.soccer)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let before = try encoder.encode(game)
        _ = game.isLive(at: game.startDate.addingTimeInterval(100 * 3600))
        let after = try encoder.encode(game)
        #expect(before == after)
        #expect(game.status.state == .live)
    }
}
