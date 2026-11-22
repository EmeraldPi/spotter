import ESPNClient
import Foundation
import SpotterFeed
import SpotterModels
import SpotterNetworking
import Testing
@testable import Spotter

/// Offline loader that records any request it is asked to make.
private actor CountingLoader: HTTPDataLoading {
    private(set) var count = 0
    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        count += 1
        throw URLError(.notConnectedToInternet)
    }
    func download(for request: URLRequest) async throws -> (URL, HTTPURLResponse) {
        count += 1
        throw URLError(.unsupportedURL)
    }
    func bytes(for request: URLRequest) async throws -> (HTTPByteStream, HTTPURLResponse) {
        count += 1
        throw URLError(.unsupportedURL)
    }
}

/// These test the preview factories (fixed data and presenter strings), not rendering.
@MainActor @Suite struct GhostGuardPreviewTests {
    /// 2026-11-21 22:30 UTC.
    private let kickoff = Date(timeIntervalSince1970: 1_795_300_200)
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }
    private let locale = Locale(identifier: "en_US")

    private static func encode(_ game: Game) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(game)
    }

    private func membership(_ game: Game, at now: Date) -> (today: Bool, liveOnly: Bool, featured: Bool) {
        let today = HomeFeedBuilder.games([game], on: .today, now: now, calendar: calendar).contains { $0.id == game.id }
        let live = HomeFeedBuilder.build(
            games: [game], day: .today, filter: FeedFilter(liveOnly: true), preferences: Preferences(), now: now,
            calendar: calendar)
        let all = HomeFeedBuilder.build(
            games: [game], day: .today, filter: FeedFilter(), preferences: Preferences(), now: now, calendar: calendar)
        return (today, !live.rows.isEmpty, all.featured.contains { $0.id == game.id })
    }

    @Test func ghostPreviewBoundary() throws {
        let game = GhostGuardPreviewData.frozenPenaltiesGame(kickoff: kickoff)
        let before = try Self.encode(game)
        let times = GhostGuardPreviewData.viewTimes(kickoff: kickoff)
        #expect(times.beforeCutoff == kickoff.addingTimeInterval(4 * 3600 - 1))
        #expect(times.atCutoff == kickoff.addingTimeInterval(4 * 3600))
        #expect(times.threeDaysLater == kickoff.addingTimeInterval(3 * 86_400))

        let early = membership(game, at: times.beforeCutoff)
        #expect(early.today && early.liveOnly && early.featured)
        #expect(game.isLive(at: times.beforeCutoff))
        for instant in [times.atCutoff, times.threeDaysLater] {
            let late = membership(game, at: instant)
            #expect(!late.today && !late.liveOnly && !late.featured)
            #expect(!game.isLive(at: instant))
        }

        // Interpretation only: the stored game is untouched, scores intact, detail frozen as cached.
        #expect(try Self.encode(game) == before)
        #expect(game.status.state == .live)
        #expect(game.status.shortDetail == "PEN")
        #expect(game.away.score != nil && game.home.score != nil)

        let ufc = GhostGuardPreviewData.ufcCardGame(start: kickoff)
        let ufcBefore = try Self.encode(ufc)
        let late = kickoff.addingTimeInterval(7.5 * 3600)
        #expect(ufc.league.sport == .mma)
        #expect(ufc.isLive(at: late))
        #expect(!ufc.isLive(at: kickoff.addingTimeInterval(9 * 3600)))
        #expect(try Self.encode(ufc) == ufcBefore)
    }

    @Test func fallbackPreviewRowsAndSummaryLines() throws {
        let when = GhostGuardPreviewData.diagnosticsDate
        func strings(_ scenario: GhostGuardPreviewData.DiagnosticsScenario)
            -> (rows: [ScheduleDiagnosticRow], lines: [String])
        {
            let store = ScheduleStore(previewGames: [])
            GhostGuardPreviewData.seedDiagnostics(scenario, into: store)
            let report = try! #require(store.lastFetchReport)
            let rows = ScheduleDiagnosticsPresentation.rows(for: report, locale: locale, timeZone: .gmt)
            let lines = store.diagnosticLogEntries.map {
                ScheduleDiagnosticsPresentation.logLine(for: $0, locale: locale, timeZone: .gmt)
            }
            return (rows, lines)
        }

        let recovered = strings(.recovered)
        let fallbackRow = try #require(recovered.rows.first { $0.details.first == "Personalized fallback" })
        #expect(fallbackRow.title == "Soccer / All leagues")
        #expect(fallbackRow.details.contains("Games: \(GhostGuardPreviewData.recoveredGameCount)"))
        #expect(fallbackRow.details.contains("Requests: 1"))
        let primaryRow = try #require(recovered.rows.first { $0.details.first == "Header" })
        #expect(primaryRow.title == fallbackRow.title)
        #expect(primaryRow.details.contains("HTTP 502"))
        let soccerSummaries = recovered.lines.filter {
            $0.hasPrefix("Soccer / All leagues") && $0.contains("Games:")
        }
        #expect(soccerSummaries.count == 2)
        #expect(Set(soccerSummaries).count == 2)
        #expect(soccerSummaries.filter { $0.contains("Personalized fallback") }.count == 1)
        #expect(recovered.lines.contains { $0.contains("Retrying once") })
        #expect(recovered.lines.contains { $0.contains("site.api.espn.com/apis/personalized/v2/scoreboard/header?sport=soccer") })

        let empty = strings(.empty)
        let emptyRow = try #require(empty.rows.first { $0.details.first == "Personalized fallback" })
        #expect(emptyRow.title == "Baseball / All leagues")
        #expect(emptyRow.details.contains("OK") && emptyRow.details.contains("Games: 0"))

        let failed = strings(.bothFailed)
        let failedFallback = try #require(failed.rows.first { $0.details.first == "Personalized fallback" })
        #expect(failedFallback.details.contains("Decode failed"))
        #expect(failed.rows.first { $0.details.first == "Header" }?.details.contains("HTTP 502") == true)
        #expect(failed.lines.filter { $0.contains("Retrying once") }.count == 1)
        #expect(when == Date(timeIntervalSince1970: 1_795_262_400))
    }

    @Test func previewFactoriesUseNoLiveServices() async throws {
        let counting = CountingLoader()
        let client = ESPNScheduleClient(loader: counting, sleep: { _ in })
        let games = GhostGuardPreviewData.previewGames(now: kickoff)
        let store = GhostGuardPreviewData.scheduleStore(games: games, client: client)
        GhostGuardPreviewData.seedDiagnostics(.recovered, into: store)
        #expect(await counting.count == 0)

        // Every competitor in every factory game has no logo URL, so nothing is fetched for artwork.
        for game in games {
            for competitor in [game.away, game.home] {
                #expect(competitor.logoURL == nil && competitor.logoDarkURL == nil)
            }
        }

        // The default preview store is offline: a refresh fails locally and keeps the seeded games.
        let offline = GhostGuardPreviewData.scheduleStore(games: games)
        let before = offline.games
        await offline.refresh()
        #expect(offline.games == before)
        #expect(offline.refreshProblem != nil)
    }
}
