#if DEBUG
import ESPNClient
import Foundation
import SpotterModels

/// Fixed, offline factories for the ghost-guard and discovery-fallback previews. Nil logo URLs, no live services:
/// the stores use the offline loader, and diagnostics are seeded through `seedDiagnosticsForPreview`.
enum GhostGuardPreviewData {
    static let soccerLeague = League(
        id: "soccer/eng.1", sport: .soccer, slug: "eng.1", name: "English Premier League", abbreviation: "EPL")
    static let ufcLeague = League(id: "mma/ufc", sport: .mma, slug: "ufc", name: "UFC", abbreviation: "UFC")

    /// 2026-11-21 12:00 UTC, the fixed instant of every seeded diagnostics report.
    static let diagnosticsDate = Date(timeIntervalSince1970: 1_795_262_400)
    static let recoveredGameCount = 41

    private static func competitor(
        _ league: League, id: String, name: String, abbreviation: String, color: String, score: String?, home: Bool
    ) -> Competitor {
        Competitor(
            key: TeamKey(leagueID: league.id, teamID: id), displayName: name, shortName: name, abbreviation: abbreviation,
            location: nil, colorHex: color, alternateColorHex: nil, logoURL: nil, logoDarkURL: nil, score: score,
            isHome: home)
    }

    /// A soccer match that ESPN left "in" with a frozen "PEN" detail: the stored state is never rewritten.
    static func frozenPenaltiesGame(kickoff: Date) -> Game {
        Game(
            id: "ghost-penalties", league: soccerLeague, startDate: kickoff, name: "Rivermouth at Oakfield Town",
            shortName: "RIV @ OAK", status: GameStatus(state: .live, shortDetail: "PEN", detail: "Penalties"),
            away: competitor(soccerLeague, id: "riv", name: "Rivermouth", abbreviation: "RIV", color: "c0392b", score: "2", home: false),
            home: competitor(soccerLeague, id: "oak", name: "Oakfield Town", abbreviation: "OAK", color: "1f6fb2", score: "2", home: true),
            broadcasts: [])
    }

    /// A UFC card whose start is the earliest prelim; the main event is still genuinely live 7.5 h later.
    static func ufcCardGame(start: Date) -> Game {
        Game(
            id: "ghost-ufc-card", league: ufcLeague, startDate: start, name: "Vega vs Doyle", shortName: "VEGA vs DOYLE",
            status: GameStatus(state: .live, shortDetail: "Rd 4 2:10", detail: "Round 4 - 2:10"),
            away: competitor(ufcLeague, id: "vega", name: "Mara Vega", abbreviation: "VEG", color: "8e44ad", score: nil, home: false),
            home: competitor(ufcLeague, id: "doyle", name: "Ike Doyle", abbreviation: "DOY", color: "27ae60", score: nil, home: true),
            broadcasts: [])
    }

    /// The same game viewed at three instants: one second before the 4 h soccer cutoff, exactly at it, and 3 days on.
    static func viewTimes(kickoff: Date) -> (beforeCutoff: Date, atCutoff: Date, threeDaysLater: Date) {
        let cutoff = kickoff.addingTimeInterval(4 * 3600)
        return (cutoff.addingTimeInterval(-1), cutoff, kickoff.addingTimeInterval(3 * 86_400))
    }

    /// Both games, anchored to `now`: the soccer game kicked off `soccerAge` earlier (default 3 h 55 min, still live for
    /// five more minutes) and the UFC card 7.5 h earlier.
    static func previewGames(now: Date, soccerAge: TimeInterval = 4 * 3600 - 300) -> [Game] {
        [
            frozenPenaltiesGame(kickoff: now.addingTimeInterval(-soccerAge)),
            ufcCardGame(start: now.addingTimeInterval(-7.5 * 3600)),
        ]
    }

    @MainActor static func scheduleStore(
        games: [Game], client: ESPNScheduleClient = ESPNScheduleClient(loader: OfflineScheduleLoader())
    ) -> ScheduleStore {
        ScheduleStore(previewGames: games, client: client)
    }

    // MARK: Diagnostics

    enum DiagnosticsScenario: Sendable {
        /// Soccer header discovery failed (502 twice); the personalized fallback recovered games.
        case recovered
        /// Baseball discovery failed; the fallback returned an empty slate (offseason).
        case empty
        /// Soccer discovery failed (502 twice) and the fallback failed to decode.
        case bothFailed
    }

    private static let headerAddress =
        "https://site.web.api.espn.com/apis/v2/scoreboard/header?sport=%@&dates=20261120-20261123&limit=500"
    private static let fallbackAddress =
        "https://site.api.espn.com/apis/personalized/v2/scoreboard/header?sport=%@&dates=20261120-20261123&limit=500"

    private static func attempt(
        _ query: LeagueQuery, _ attempt: Int, address: String, outcome: ScheduleDiagnosticOutcome, games: Int
    ) -> ScheduleAttemptDiagnostic {
        ScheduleAttemptDiagnostic(
            query: query, urlIndex: 0, attempt: attempt,
            request: URL(string: String(format: address, query.sport.rawValue)).flatMap {
                ScheduleRequestLabel(url: $0, query: query)
            },
            outcome: outcome, duration: .milliseconds(attempt == 1 ? 850 : 900), gameCount: games,
            timestamp: diagnosticsDate)
    }

    /// Seeds a report and verbose log lines in the order the client emits them. Memory only; no request is made.
    @MainActor static func seedDiagnostics(_ scenario: DiagnosticsScenario, into store: ScheduleStore) {
        let sport: Sport = scenario == .empty ? .baseball : .soccer
        let primary = LeagueQuery(sport: sport, leagueSlug: nil)
        let fallback = LeagueQuery(sport: sport, leagueSlug: nil, endpoint: .personalized)
        let primaryAttempts = [
            attempt(primary, 1, address: headerAddress, outcome: .httpStatus(502), games: 0),
            attempt(primary, 2, address: headerAddress, outcome: .httpStatus(502), games: 0),
        ]
        let primaryDone = ScheduleQueryDiagnostic(
            query: primary, outcome: .httpStatus(502), attemptsUsed: 2, requestCount: 1, duration: .seconds(3),
            gameCount: 0, timestamp: diagnosticsDate, attempts: primaryAttempts)

        let fallbackOutcome: ScheduleDiagnosticOutcome
        let fallbackGames: Int
        switch scenario {
        case .recovered: (fallbackOutcome, fallbackGames) = (.ok, recoveredGameCount)
        case .empty: (fallbackOutcome, fallbackGames) = (.ok, 0)
        case .bothFailed: (fallbackOutcome, fallbackGames) = (.decode, 0)
        }
        let fallbackAttempt = attempt(fallback, 1, address: fallbackAddress, outcome: fallbackOutcome, games: fallbackGames)
        let fallbackDone = ScheduleQueryDiagnostic(
            query: fallback, outcome: fallbackOutcome, attemptsUsed: 1, requestCount: 1, duration: .milliseconds(1200),
            gameCount: fallbackGames, timestamp: diagnosticsDate, attempts: [fallbackAttempt])

        store.seedDiagnosticsForPreview(
            report: ScheduleFetchReport(queries: [primaryDone, fallbackDone], timestamp: diagnosticsDate, duration: .seconds(5)),
            events: [
                .attemptFinished(primaryAttempts[0]), .retryScheduled(query: primary, urlIndex: 0, timestamp: diagnosticsDate),
                .attemptFinished(primaryAttempts[1]), .queryFinished(primaryDone),
                .attemptFinished(fallbackAttempt), .queryFinished(fallbackDone),
            ])
    }

    @MainActor static func diagnosticsStore(_ scenario: DiagnosticsScenario) -> ScheduleStore {
        let store = scheduleStore(games: [])
        seedDiagnostics(scenario, into: store)
        return store
    }
}
#endif
