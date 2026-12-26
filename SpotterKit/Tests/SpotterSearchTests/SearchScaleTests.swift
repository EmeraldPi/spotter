import Foundation
import Testing

@testable import SpotterModels
@testable import SpotterSearch

@Suite struct SearchScaleTests {
    typealias F = SearchFixtures

    // MARK: schedule

    @Test func twoDayWindowUsesLocalCalendar() throws {
        var calendar = F.calendar
        calendar.timeZone = TimeZone(identifier: "America/New_York")!  // now = 07:00 local Nov 21
        let a = F.competitor(id: "a", name: "Alpha Hawks"), b = F.competitor(id: "b", name: "Beta Hawks")
        let c = F.competitor(id: "c", name: "Gamma Hawks"), d = F.competitor(id: "d", name: "Delta Hawks")
        let ufc = League(id: "mma/ufc", sport: .mma, slug: "ufc", name: "UFC", abbreviation: "UFC")
        let startOfToday = calendar.startOfDay(for: F.now)
        let dayAfter = calendar.date(byAdding: .day, value: 2, to: startOfToday)!
        let games = [
            F.game(id: "yesterday-final", start: startOfToday.addingTimeInterval(-60), state: .final, away: a, home: b),
            // 8 h before `now`: an MMA card (9 h window) is still validly live; most sports' windows are shorter.
            F.game(
                id: "carryover-live", league: ufc, start: startOfToday.addingTimeInterval(-3600), state: .live,
                away: c, home: d),
            F.game(id: "tonight", start: startOfToday.addingTimeInterval(23 * 3600 + 1800), away: a, home: c),
            F.game(id: "last-minute-tomorrow", start: dayAfter.addingTimeInterval(-60), away: b, home: d),
            F.game(id: "day-after", start: dayAfter, away: b, home: d),
        ]
        let results = try SearchEngine.searchSchedule("hawks", games: games, now: F.now, calendar: calendar)
        #expect(Set(results.games.map(\.id)) == ["carryover-live", "tonight", "last-minute-tomorrow"])
    }

    @Test func duplicateGameIDsDoNotDuplicateGamesOrTeams() throws {
        let a = F.competitor(id: "a", name: "Alpha Hawks"), b = F.competitor(id: "b", name: "Beta Hawks")
        let conflicting = F.competitor(id: "z", name: "Zeta Hawks")
        let first = F.game(id: "1", away: a, home: b)
        let second = F.game(id: "1", away: conflicting, home: b)
        let results = try SearchEngine.searchSchedule("hawks", games: [first, second], now: F.now, calendar: F.calendar)
        #expect(results.games == [first])
        #expect(Set(results.teams.map(\.id)) == [a.key, b.key])
        #expect(results.teams.count == 2)
    }

    @Test func sameIDInDifferentLeaguesIsTwoTeams() throws {
        let nbaTeam = F.competitor("basketball/nba", id: "9", name: "Phoenix Suns")
        let nhlTeam = F.competitor("hockey/nhl", id: "9", name: "Phoenix Coyotes")
        let other = F.competitor(id: "1", name: "Other")
        let games = [
            F.game(id: "1", away: nbaTeam, home: other),
            F.game(id: "2", league: F.nhl, away: nhlTeam, home: F.competitor("hockey/nhl", id: "2", name: "Rest")),
        ]
        let results = try SearchEngine.searchSchedule("phoenix", games: games, now: F.now, calendar: F.calendar)
        #expect(results.teams.count == 2)
        #expect(Set(results.teams.map(\.league.id)) == ["basketball/nba", "hockey/nhl"])
    }

    @Test func liveThenUpcomingIsNextGame() throws {
        let a = F.competitor(id: "a", name: "Alpha Hawks"), b = F.competitor(id: "b", name: "Beta Foxes")
        let c = F.competitor(id: "c", name: "Gamma Owls")
        let soon = F.game(id: "soon", start: F.hours(1), away: a, home: b)
        let later = F.game(id: "later", start: F.hours(5), away: a, home: c)
        var results = try SearchEngine.searchSchedule("alpha", games: [later, soon], now: F.now, calendar: F.calendar)
        #expect(results.teams.first?.nextGame?.id == "soon")
        let live = F.game(id: "live", start: F.hours(-1), state: .live, away: c, home: a)
        results = try SearchEngine.searchSchedule("alpha", games: [later, soon, live], now: F.now, calendar: F.calendar)
        #expect(results.teams.first?.nextGame?.id == "live")
    }

    @Test func stalePastScheduledGameIsNeverNextGame() throws {
        let a = F.competitor(id: "a", name: "Alpha Hawks"), b = F.competitor(id: "b", name: "Beta Foxes")
        let c = F.competitor(id: "c", name: "Gamma Owls")
        let stale = F.game(id: "stale", start: F.hours(-4), away: a, home: b)
        let future = F.game(id: "future", start: F.hours(3), away: a, home: c)
        var results = try SearchEngine.searchSchedule("alpha", games: [stale, future], now: F.now, calendar: F.calendar)
        #expect(results.teams.first?.nextGame?.id == "future")
        results = try SearchEngine.searchSchedule("alpha", games: [stale], now: F.now, calendar: F.calendar)
        #expect(results.teams.count == 1)
        #expect(results.teams.first?.nextGame == nil)
        #expect(results.teams.first?.latestFinalGame == nil)
        // An unknown state is not a next game either.
        let unknown = F.game(id: "u", start: F.hours(2), state: .unknown, away: a, home: b)
        results = try SearchEngine.searchSchedule("alpha", games: [unknown], now: F.now, calendar: F.calendar)
        #expect(results.teams.first?.nextGame == nil)
        #expect(results.teams.first?.latestFinalGame == nil)
    }

    @Test func finalsOnlyTeamSurfacesLatestFinalAsLatestFinalGame() throws {
        let a = F.competitor(id: "a", name: "Alpha Hawks"), b = F.competitor(id: "b", name: "Beta Foxes")
        let c = F.competitor(id: "c", name: "Gamma Owls")
        let earlyFinal = F.game(id: "early-final", start: F.hours(-5), state: .final, away: a, home: b)
        let lateFinal = F.game(id: "late-final", start: F.hours(-1), state: .final, away: c, home: a)
        var results = try SearchEngine.searchSchedule(
            "alpha", games: [earlyFinal, lateFinal], now: F.now, calendar: F.calendar)
        #expect(results.teams.first?.nextGame == nil)
        #expect(results.teams.first?.latestFinalGame?.id == "late-final")
        // A scheduled game still wins as the next game, and no final is surfaced alongside it.
        let scheduled = F.game(id: "scheduled", start: F.hours(3), away: a, home: b)
        results = try SearchEngine.searchSchedule(
            "alpha", games: [earlyFinal, scheduled], now: F.now, calendar: F.calendar)
        #expect(results.teams.first?.nextGame?.id == "scheduled")
        #expect(results.teams.first?.latestFinalGame == nil)
    }

    @Test func teamMetadataUsesNextGameOrEarliestWindowGame() throws {
        let other = F.competitor(id: "o", name: "Other Team")
        let oldLabel = F.competitor(id: "a", name: "Alpha Old", abbr: "OLD")
        let newLabel = F.competitor(id: "a", name: "Alpha New", abbr: "NEW")
        let final = F.game(id: "f", start: F.hours(-3), state: .final, away: oldLabel, home: other)
        let scheduled = F.game(id: "s", start: F.hours(4), away: newLabel, home: other)
        var results = try SearchEngine.searchSchedule("alpha", games: [final, scheduled], now: F.now, calendar: F.calendar)
        #expect(results.teams.first?.team.displayName == "Alpha New")
        #expect(results.teams.first?.nextGame?.id == "s")
        // Finals only: no next game, earliest window game's labels, latest final surfaced for display.
        let final2 = F.game(id: "f2", start: F.hours(-1), state: .final, away: newLabel, home: other)
        results = try SearchEngine.searchSchedule("alpha", games: [final2, final], now: F.now, calendar: F.calendar)
        #expect(results.teams.count == 1)
        #expect(results.teams.first?.nextGame == nil)
        #expect(results.teams.first?.latestFinalGame?.id == "f2")
        #expect(results.teams.first?.team.displayName == "Alpha Old")
        #expect(results.teams.first?.team.abbreviation == "OLD")
    }

    @Test func hiddenLeagueRemainsSearchable() throws {
        // The engine has no notion of hidden leagues: every league in the window is searched.
        let g = F.game(id: "h", league: F.nhl, away: F.competitor("hockey/nhl", id: "1", name: "Ice Hawks"),
            home: F.competitor("hockey/nhl", id: "2", name: "Snow Owls"))
        let results = try SearchEngine.searchSchedule("hawks", games: [g], now: F.now, calendar: F.calendar)
        #expect(results.games.count == 1 && results.teams.count == 1)
    }

    @Test func gamesSortLiveScheduledFinalThenStart() throws {
        let a = F.competitor(id: "a", name: "Hawks A"), b = F.competitor(id: "b", name: "Hawks B")
        let games = [
            F.game(id: "fin", start: F.hours(-2), state: .final, away: a, home: b),
            F.game(id: "sched2", start: F.hours(3), away: a, home: b),
            F.game(id: "sched1", start: F.hours(2), away: a, home: b),
            F.game(id: "live", start: F.hours(-1), state: .live, away: a, home: b),
        ]
        let results = try SearchEngine.searchSchedule("hawks", games: games, now: F.now, calendar: F.calendar)
        #expect(results.games.map(\.id) == ["live", "sched1", "sched2", "fin"])
    }

    @Test func splitWorkersComposeWithoutCrossSectionScanning() async throws {
        let a = F.competitor(id: "a", name: "Memphis Grizzlies"), b = F.competitor(id: "b", name: "Cleveland Cavaliers")
        let games = [F.game(id: "1", away: a, home: b)]
        let sources = [F.content(channels: [F.channel("PPV: Memphis Grizzlies @ Cleveland Cavaliers")])]
        let snapshot = F.snapshot(sources, games: games)
        let query = "Grizzlies Cavaliers"

        let channelsOnly = try await SearchEngine.searchChannelsOffMain(query, snapshot: F.snapshot(sources))
        let scheduleOnly = try await SearchEngine.searchScheduleOffMain(
            query, games: games, now: F.now, calendar: F.calendar)
        #expect(channelsOnly.teams.isEmpty && channelsOnly.games.isEmpty)
        #expect(!channelsOnly.hasMoreTeams && !channelsOnly.hasMoreGames)
        #expect(scheduleOnly.channels.isEmpty && !scheduleOnly.hasMoreChannels)

        let composed = try await SearchEngine.searchOffMain(query, snapshot: snapshot, now: F.now, calendar: F.calendar)
        let sync = try SearchEngine.search(query, snapshot: snapshot, now: F.now, calendar: F.calendar)
        #expect(composed == sync)
        #expect(composed.teams == scheduleOnly.teams && composed.games == scheduleOnly.games)
        #expect(composed.channels == channelsOnly.channels)
        #expect(!composed.games.isEmpty && !composed.channels.isEmpty)
        #expect(composed.teams.isEmpty)  // no single team carries both words
    }

    // MARK: scale

    @Test func hundredThousandChannelsStayCapped() throws {
        let query = "Zephyr Monday"
        var list: [Channel] = []
        list.reserveCapacity(100_000)
        for index in 0..<100_000 {
            switch index {
            case 99_990..<99_995:  // tier 1, near the end
                list.append(F.channel("Zephyr Monday", key: "t1-\(index)"))
            case 99_000..<99_100:  // tier 2 (100 hits, cap 50)
                list.append(F.channel("Big Zephyr Monday Show \(index)", key: "t2-\(index)"))
            case 98_000..<98_100:  // tier 3: tokens in another order
                list.append(F.channel("Monday: Zephyr Main Event \(index)", key: "t3-\(index)"))
            case 97_000..<97_010:  // tier 4: needs group text
                list.append(F.channel("Monday Filler \(index)", key: "t4-\(index)", group: "Zephyr Sports"))
            default:
                list.append(F.channel("Filler \(index)", key: "f-\(index)"))
            }
        }
        func keys(_ results: SearchResults) -> [String] {
            results.channels.map { String($0.id.rawValue.split(separator: "/").last!) }
        }
        let results = try SearchEngine.searchChannels(query, snapshot: F.snapshot([F.content(channels: list)]))
        #expect(results.channels.count == SearchEngine.channelLimit)
        #expect(results.hasMoreChannels)
        #expect(keys(results) == (99_990..<99_995).map { "t1-\($0)" } + (99_000..<99_045).map { "t2-\($0)" })

        // Tiers 3 and 4 only (no tier 1/2 hits): tier 3 fills the cap, tier 4 is cut off.
        let tail = try SearchEngine.searchChannels(
            query, snapshot: F.snapshot([F.content(channels: Array(list[..<99_000]))]))
        #expect(keys(tail) == (98_000..<98_050).map { "t3-\($0)" })
        #expect(tail.hasMoreChannels)

        // Few tier 3 hits: tier 4 follows them in playlist order, nothing truncated.
        let small = try SearchEngine.searchChannels(
            query, snapshot: F.snapshot([F.content(channels: Array(list[97_000..<98_020]))]))
        #expect(
            keys(small) == (98_000..<98_020).map { "t3-\($0)" } + (97_000..<97_010).map { "t4-\($0)" })
        #expect(!small.hasMoreChannels)
    }

    @Test func hundredThousandGamesAndTeamsStayCapped() throws {
        var games: [Game] = []
        for index in 0..<2_000 {
            let away = F.competitor(id: "a\(index)", name: "Hawks Away \(index)")
            let home = F.competitor(id: "h\(index)", name: "Hawks Home \(index)")
            games.append(F.game(id: "g\(index)", start: F.hours(1 + Double(index % 20) / 10), away: away, home: home))
        }
        let results = try SearchEngine.searchSchedule("hawks", games: games, now: F.now, calendar: F.calendar)
        #expect(results.teams.count == SearchEngine.teamLimit && results.hasMoreTeams)
        #expect(results.games.count == SearchEngine.gameLimit && results.hasMoreGames)
        #expect(results.channels.isEmpty)
    }

    @Test func cancelledSearchThrows() async {
        let snapshot = F.snapshot([F.content(channels: [F.channel("ESPN")])])
        let task = Task { () async throws -> SearchResults in
            while !Task.isCancelled { await Task.yield() }
            return try await SearchEngine.searchOffMain("espn", snapshot: snapshot, now: F.now, calendar: F.calendar)
        }
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }

        let channelTask = Task { () async throws -> SearchResults in
            while !Task.isCancelled { await Task.yield() }
            return try await SearchEngine.searchChannelsOffMain("espn", snapshot: snapshot)
        }
        channelTask.cancel()
        await #expect(throws: CancellationError.self) { try await channelTask.value }

        let scheduleTask = Task { () async throws -> SearchResults in
            while !Task.isCancelled { await Task.yield() }
            return try await SearchEngine.searchScheduleOffMain("espn", games: [], now: F.now, calendar: F.calendar)
        }
        scheduleTask.cancel()
        await #expect(throws: CancellationError.self) { try await scheduleTask.value }
    }
}
