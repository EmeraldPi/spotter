import Foundation
import SpotterModels
import Testing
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
}
