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

    private func rows(_ queries: [ScheduleQueryDiagnostic]) -> [ScheduleDiagnosticRow] {
        ScheduleDiagnosticsPresentation.rows(
            for: ScheduleFetchReport(queries: queries, timestamp: when, duration: .seconds(1)), locale: locale, timeZone: zone)
    }

    @Test func rowsExposeQueryIdentityOutcomeAttemptsAndTiming() {
        let rows = rows([
            query(.ok, games: 7),
            query(.httpStatus(502), sport: .basketball, slug: "nba", endpoint: .siteScoreboard, attempts: 2, requests: 2, games: 4,
                  duration: .seconds(32)),
        ])
        #expect(rows.map(\.id) == [0, 1])
        #expect(rows[0].title == "Soccer / All leagues")
        #expect(rows[0].details.prefix(5) == ["Header", "OK", "Attempts per URL: 1", "Requests: 1", "Games: 7"])
        #expect(rows[0].details[5] == "850 ms")
        #expect(rows[0].details[6].contains("2027"))
        #expect(rows[0].details[6].contains("8:00:00"))
        #expect(rows[1].title == "Basketball / nba")
        #expect(rows[1].details.prefix(5) == ["Scoreboard", "HTTP 502", "Attempts per URL: 2", "Requests: 2", "Games: 4"])
        #expect(rows[1].details[5] == "32 sec")
    }

    @Test func verboseOnlyAppendsAndLabelsFullRefreshes() {
        let report = ScheduleFetchReport(queries: [query(.ok)], timestamp: when, duration: .seconds(1))
        let off = ScheduleDiagnosticsPresentation.rows(for: report, locale: locale, timeZone: zone)[0].details
        let on = ScheduleDiagnosticsPresentation.rows(for: report, locale: locale, timeZone: zone, verbose: true)[0].details
        #expect(Array(on.prefix(off.count)) == off)
        #expect(on.contains("Full refresh"))
        #expect(!on.contains { $0.hasPrefix("Poll ·") })
    }

    @Test func verbosePollShowsCoverageAndPublication() {
        let summary = query(.ok).enriched(matched: 2, missing: 1, failed: 0, publishedAt: when)
        let report = ScheduleFetchReport(queries: [summary], timestamp: when, duration: .seconds(1),
                                         kind: .poll, startedAt: when.addingTimeInterval(-1), publishedAt: when)
        let details = ScheduleDiagnosticsPresentation.rows(for: report, locale: locale, timeZone: zone, verbose: true)[0].details
        #expect(details.contains("Poll · Targets: 3 · Matched: 2 · Missing: 1 · Failed: 0"))
        #expect(details.contains { $0.hasPrefix("Started:") })
        #expect(details.contains { $0.hasPrefix("Published:") })
    }

    @Test func everyOutcomeHasFixedCopy() {
        let all: [(ScheduleDiagnosticOutcome, String)] = [
            (.ok, "OK"), (.httpStatus(404), "HTTP 404"), (.timeout, "Timed out"), (.decode, "Decode failed"),
            (.network, "Network failure"), (.cancelled, "Cancelled"),
        ]
        for (outcome, text) in all { #expect(ScheduleDiagnosticsPresentation.outcomeText(outcome) == text) }
        #expect(rows(all.map { query($0.0) }).map { $0.details[1] } == all.map(\.1))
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
    }

    /// New report fields (kind/target counts/publication) never leak into the existing row projection.
    @Test func pollReportRowsKeepExistingProjection() {
        let enriched = ScheduleQueryDiagnostic(
            query: LeagueQuery(sport: .basketball, leagueSlug: "nba"), outcome: .ok, attemptsUsed: 1, requestCount: 1,
            duration: .seconds(1), gameCount: 3, timestamp: when, attempts: [],
            matchedTargetCount: 1, missingTargetCount: 2, failedTargetCount: 0, publishedAt: when)
        let rows = ScheduleDiagnosticsPresentation.rows(
            for: ScheduleFetchReport(queries: [enriched], timestamp: when, duration: .seconds(2), kind: .poll, startedAt: when, publishedAt: when),
            locale: locale, timeZone: zone)
        #expect(rows.count == 1)
        #expect(rows[0].details.count == 7)
        #expect(rows[0].details.prefix(5) == ["Header", "OK", "Attempts per URL: 1", "Requests: 1", "Games: 3"])
    }

    @Test func staticCopyIsExact() {
        #expect(ScheduleDiagnosticsPresentation.screenTitle == "Diagnostics")
        #expect(ScheduleDiagnosticsPresentation.noDiagnosticsText == "No schedule diagnostics yet.")
        #expect(ScheduleDiagnosticsPresentation.noLogEntriesText == "No log entries yet.")
        #expect(ScheduleDiagnosticsPresentation.verboseToggleTitle == "Verbose request logging")
        #expect(ScheduleDiagnosticsPresentation.lastCheckCaption == "This shows the last completed full refresh or live poll.")
        #expect(
            ScheduleDiagnosticsPresentation.verboseFooter
                == "Summary logs are always on. Verbose mode adds request attempts and retries. Turning it off removes request details. Logs stay on this device and are cleared when Spotter restarts.")
    }
}
