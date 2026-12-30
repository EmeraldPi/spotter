import ESPNClient
import Foundation
import SpotterModels
import Testing
@testable import Spotter

struct ScheduleDiagnosticsPresentationTests {
    private let locale = Locale(identifier: "en_US")
    private let zone = TimeZone(identifier: "UTC")!
    private let when = Date(timeIntervalSince1970: 1_800_000_000)  // 2027-01-15 08:00:00 UTC

    private func query(
        _ outcome: ScheduleDiagnosticOutcome, sport: Sport = .soccer, slug: String? = nil,
        endpoint: ScheduleEndpoint = .header, attempts: Int = 1, requests: Int = 1, games: Int = 0,
        duration: Duration = .milliseconds(850)
    ) -> ScheduleQueryDiagnostic {
        ScheduleQueryDiagnostic(
            query: LeagueQuery(sport: sport, leagueSlug: slug, endpoint: endpoint), outcome: outcome,
            attemptsUsed: attempts, requestCount: requests, duration: duration, gameCount: games, timestamp: when,
            attempts: [])
    }

    private func overview(full: [ScheduleQueryDiagnostic]?, poll: [ScheduleQueryDiagnostic]? = nil) -> ScheduleDiagnosticsOverview? {
        ScheduleDiagnosticsPresentation.overview(
            full: full.map { ScheduleFetchReport(queries: $0, timestamp: when, duration: .seconds(3)) },
            poll: poll.map { ScheduleFetchReport(queries: $0, timestamp: when, duration: .seconds(1), kind: .poll) },
            games: [GhostGuardPreviewData.frozenPenaltiesGame(kickoff: when)], locale: locale, timeZone: zone)
    }

    @Test func healthyCheckNamesFeedsAndCountsGames() throws {
        let overview = try #require(overview(full: [
            query(.ok, games: 7), query(.ok, sport: .basketball, slug: "nba", games: 1), query(.ok, sport: .football, slug: "nfl"),
        ]))
        #expect(overview.headline == "All feeds working")
        #expect(overview.status == .ok)
        #expect(overview.detail.hasPrefix("Last full refresh: ") && overview.detail.hasSuffix(" · 8 games · 3 sec"))
        #expect(overview.scheduleFeeds.map(\.title) == ["Soccer", "NBA", "NFL"])
        #expect(overview.scheduleFeeds.map(\.summary) == ["7 games", "1 game", "No games"])
        #expect(overview.problems.isEmpty)
        #expect(ScheduleDiagnosticsPresentation.groupSummary(overview.scheduleFeeds) == "3 OK")
    }

    @Test func problemsComeFirstAndABackupJoinsItsFeed() throws {
        let overview = try #require(overview(full: [
            query(.ok, sport: .hockey, games: 2), query(.httpStatus(502), games: 0), query(.timeout, sport: .baseball),
            query(.ok, endpoint: .personalized, games: 41), query(.decode, sport: .baseball, endpoint: .personalized),
        ]))
        #expect(overview.headline == "1 feed failed")
        #expect(overview.status == .failed)
        #expect(overview.scheduleFeeds.map(\.title) == ["Baseball", "Soccer", "Hockey"])
        #expect(overview.scheduleFeeds.map(\.status) == [.failed, .recovered, .ok])
        #expect(overview.scheduleFeeds.map(\.summary) == ["Timed out", "41 games · Backup", "2 games"])
        #expect(overview.scheduleFeeds.map { $0.parts.map(\.title) }
            == [["Header", "Personalized fallback"], ["Header", "Personalized fallback"], ["Header"]])
        #expect(ScheduleDiagnosticsPresentation.groupSummary(overview.scheduleFeeds) == "1 of 3 failed")
    }

    @Test func onlyRecoveredFeedsReadAsBackupUse() throws {
        let overview = try #require(overview(full: [query(.httpStatus(502)), query(.ok, endpoint: .personalized, games: 4)]))
        #expect(overview.headline == "1 feed used its backup")
        #expect(overview.status == .recovered)
        #expect(ScheduleDiagnosticsPresentation.groupSummary(overview.scheduleFeeds) == "1 used backup")
    }

    @Test func liveFeedsShowCoverageAndTheLeagueName() throws {
        let live = query(.ok, slug: "eng.1", endpoint: .siteScoreboard).enriched(matched: 2, missing: 1, failed: 0, publishedAt: when)
        let overview = try #require(overview(full: nil, poll: [live, query(.ok, slug: "xyz.9", games: 3)]))
        #expect(overview.detail == "No full refresh yet")
        #expect(overview.liveFeeds.map(\.title) == ["English Premier League", "xyz.9"])
        #expect(overview.liveFeeds.map(\.summary) == ["2 of 3 updated", "3 games"])
        #expect(overview.liveDetail?.hasPrefix("Last update: ") == true)
        #expect(overview.liveFeeds[0].parts[0].facts.contains(
            ScheduleDiagnosticFact(label: "Live games", value: "2 updated · 1 missing · 0 failed")))
    }

    @Test func feedIDsStayUniqueForRepeatedQueries() throws {
        let overview = try #require(overview(full: [query(.ok), query(.ok)], poll: [query(.ok)]))
        #expect(Set((overview.scheduleFeeds + overview.liveFeeds).map(\.id)).count == 3)
    }

    @Test func noOverviewBeforeTheFirstCheck() {
        #expect(overview(full: nil) == nil)
    }

    @Test @MainActor func aLivePollNeverHidesTheFullRefresh() {
        let store = ScheduleStore(previewGames: [])
        let full = ScheduleFetchReport(queries: [query(.ok, games: 7)], timestamp: when, duration: .seconds(1))
        let poll = ScheduleFetchReport(queries: [query(.ok)], timestamp: when, duration: .seconds(1), kind: .poll)
        store.seedDiagnosticsForPreview(report: full, events: [])
        store.seedDiagnosticsForPreview(report: poll, events: [])
        #expect(store.lastFullReport == full)
        #expect(store.lastPollReport == poll)
        store.seedDiagnosticsForPreview(report: full, events: [])
        #expect(store.lastPollReport == poll)
    }

    @Test func factsListEveryRequest() throws {
        let soccer = LeagueQuery(sport: .soccer, leagueSlug: nil)
        let attempt = ScheduleAttemptDiagnostic(
            query: soccer, urlIndex: 0, attempt: 1, request: nil, outcome: .httpStatus(502), duration: .milliseconds(850),
            gameCount: 0, timestamp: when)
        let done = ScheduleQueryDiagnostic(
            query: soccer, outcome: .httpStatus(502), attemptsUsed: 2, requestCount: 1, duration: .seconds(3), gameCount: 0,
            timestamp: when, attempts: [attempt], publishedAt: when)
        let facts = ScheduleDiagnosticsPresentation.facts(
            for: done,
            in: ScheduleFetchReport(queries: [done], timestamp: when, duration: .seconds(3), startedAt: when.addingTimeInterval(-3)),
            locale: locale, timeZone: zone)
        #expect(facts.map(\.label) == [
            "Result", "Games", "Duration", "Finished", "Shown in app after", "Requests", "Attempts per URL", "Request 1, attempt 1",
        ])
        #expect(facts[0].value == "HTTP 502")
        #expect(facts[2].value == "3 sec")
        #expect(facts[3].value.contains("2027") && facts[3].value.contains("8:00:00"))
        #expect(facts[4].value == "3 sec")
        #expect(facts[7].value == "HTTP 502 · 850 ms · Request details unavailable.")
    }

    @Test func everyOutcomeHasFixedCopy() {
        let all: [(ScheduleDiagnosticOutcome, String)] = [
            (.ok, "OK"), (.httpStatus(404), "HTTP 404"), (.timeout, "Timed out"), (.decode, "Decode failed"),
            (.network, "Network failure"), (.cancelled, "Cancelled"),
        ]
        for (outcome, text) in all { #expect(ScheduleDiagnosticsPresentation.outcomeText(outcome) == text) }
    }

    @Test func logTemplatesArePinned() throws {
        let soccer = LeagueQuery(sport: .soccer, leagueSlug: nil)
        let label = try #require(
            ScheduleRequestLabel(
                url: URL(string: "https://site.web.api.espn.com/apis/v2/scoreboard/header?sport=soccer&dates=20270115-20270116")!,
                query: soccer))
        let attempt = ScheduleAttemptDiagnostic(
            query: soccer, urlIndex: 1, attempt: 2, request: label, outcome: .timeout, duration: .seconds(15), gameCount: 0,
            timestamp: when)
        func line(_ event: ScheduleFetchEvent) -> String {
            ScheduleDiagnosticsPresentation.logLine(for: ScheduleDiagnosticLogEntry(event: event), locale: locale, timeZone: zone)
        }
        #expect(
            line(.attemptFinished(attempt))
                == "Soccer / All leagues · Request 2 · Attempt 2 · Timed out · 15 sec · site.web.api.espn.com/apis/v2/scoreboard/header?sport=soccer&dates=20270115-20270116")
        #expect(
            line(.attemptFinished(ScheduleAttemptDiagnostic(
                query: soccer, urlIndex: 0, attempt: 1, request: nil, outcome: .network, duration: .milliseconds(5),
                gameCount: 0, timestamp: when)))
                == "Soccer / All leagues · Request 1 · Attempt 1 · Network failure · 5 ms · Request details unavailable.")
        #expect(
            line(.retryScheduled(query: soccer, urlIndex: 0, timestamp: when))
                == "Soccer / All leagues · Request 1 · Retrying once in 2 seconds")
        #expect(
            line(.queryFinished(query(.ok, attempts: 2, games: 3, duration: .seconds(3))))
                == "Soccer / All leagues · OK · Games: 3 · Attempts per URL: 2 · 3 sec")
        let stamp = ScheduleDiagnosticsPresentation.logTimestamp(
            for: ScheduleDiagnosticLogEntry(event: .retryScheduled(query: soccer, urlIndex: 0, timestamp: when)),
            locale: locale, timeZone: zone)
        #expect(stamp.contains("2027") && stamp.contains("8:00:00"))
    }

    @Test func unsafeLeagueSlugIsNotDisplayed() {
        let hostile = LeagueQuery(sport: .soccer, leagueSlug: "x?password=SECRET-SLUG")
        #expect(ScheduleDiagnosticsPresentation.queryName(hostile) == "Soccer / Unknown league")
        #expect(ScheduleDiagnosticsPresentation.feedTitle(hostile, leagueNames: [:]) == "Unknown league")
    }

    @Test func staticCopyIsExact() {
        #expect(ScheduleDiagnosticsPresentation.screenTitle == "Diagnostics")
        #expect(ScheduleDiagnosticsPresentation.noDiagnosticsText == "No schedule diagnostics yet.")
        #expect(ScheduleDiagnosticsPresentation.noLogEntriesText == "No log entries yet.")
        #expect(ScheduleDiagnosticsPresentation.verboseToggleTitle == "Verbose request logging")
        #expect(
            ScheduleDiagnosticsPresentation.verboseFooter
                == "Summary logs are always on. Verbose mode adds request attempts and retries. Turning it off removes request details. Logs stay on this device and are cleared when Spotter restarts.")
    }
}
