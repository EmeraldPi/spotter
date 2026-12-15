import ESPNClient
import Foundation
import SpotterModels

/// Pure projection of typed diagnostics into display strings. Only typed/sanitized fields are used; no Error, URL or
/// query object is ever interpolated.
enum ScheduleDiagnosticsPresentation {
    static let screenTitle = "Diagnostics"
    static let lastCheckTitle = "Last schedule check"
    static let recentLogsTitle = "Recent logs"
    static let noDiagnosticsText = "No schedule diagnostics yet."
    static let noLogEntriesText = "No log entries yet."
    static let lastCheckCaption = "This shows the last completed full refresh or live poll."
    static let verboseToggleTitle = "Verbose request logging"
    static let verboseFooter =
        "Summary logs are always on. Verbose mode adds request attempts and retries. Turning it off removes request details. Logs stay on this device and are cleared when Spotter restarts."

    static func discardText(_ reason: ScheduleStore.DiscardedPollReason) -> String {
        switch reason {
        case .cancelled: "Last discarded poll: cancelled"
        case .supersededByFullRefresh: "Last discarded poll: superseded by a full refresh"
        }
    }

    static func rows(for report: ScheduleFetchReport, locale: Locale, timeZone: TimeZone, verbose: Bool = false) -> [ScheduleDiagnosticRow] {
        report.queries.enumerated().map { index, query in
            var extra: [String] = []
            if verbose {
                if report.kind == .poll {
                    let matched = query.matchedTargetCount
                    let missing = query.missingTargetCount
                    let failed = query.failedTargetCount
                    extra.append("Poll · Targets: \(matched + missing + failed) · Matched: \(matched) · Missing: \(missing) · Failed: \(failed)")
                } else {
                    extra.append("Full refresh")
                }
                if let start = report.startedAt {
                    extra.append("Started: \(timestampText(start, locale: locale, timeZone: timeZone))")
                    extra.append("Query completed: \(Int(query.timestamp.timeIntervalSince(start) * 1000)) ms after start")
                    if let published = query.publishedAt {
                        extra.append("Published: \(Int(published.timeIntervalSince(start) * 1000)) ms after start")
                    }
                }
            }
            return ScheduleDiagnosticRow(
                id: index,
                title: queryName(query.query),
                details: [
                    endpointName(query.query.endpoint),
                    outcomeText(query.outcome),
                    "Attempts per URL: \(query.attemptsUsed)",
                    "Requests: \(query.requestCount)",
                    "Games: \(query.gameCount)",
                    durationText(query.duration, locale: locale),
                    timestampText(query.timestamp, locale: locale, timeZone: timeZone),
                ] + extra)
        }
    }

    static func logLine(for entry: ScheduleDiagnosticLogEntry, locale: Locale, timeZone: TimeZone) -> String {
        switch entry.event {
        case .queryFinished(let query):
            // Only the fallback leg names its endpoint, so the two "All leagues" lines differ; other lines are unchanged.
            var parts = [queryName(query.query)]
            if query.query.endpoint == .personalized { parts.append(endpointName(.personalized)) }
            parts += [
                outcomeText(query.outcome), "Games: \(query.gameCount)", "Attempts per URL: \(query.attemptsUsed)",
                durationText(query.duration, locale: locale),
            ]
            return parts.joined(separator: " · ")
        case .attemptFinished(let attempt):
            return [
                queryName(attempt.query), "Request \(attempt.urlIndex + 1)", "Attempt \(attempt.attempt)",
                outcomeText(attempt.outcome), durationText(attempt.duration, locale: locale),
                attempt.request?.text ?? ScheduleRequestLabel.unavailableText,
            ].joined(separator: " · ")
        case .retryScheduled(let query, let urlIndex, _):
            return "\(queryName(query)) · Request \(urlIndex + 1) · Retrying once in 2 seconds"
        }
    }

    /// The event's own time, shown beside (not inside) the log line.
    static func logTimestamp(for entry: ScheduleDiagnosticLogEntry, locale: Locale, timeZone: TimeZone) -> String {
        let date: Date
        switch entry.event {
        case .queryFinished(let query): date = query.timestamp
        case .attemptFinished(let attempt): date = attempt.timestamp
        case .retryScheduled(_, _, let timestamp): date = timestamp
        }
        return timestampText(date, locale: locale, timeZone: timeZone)
    }

    static func queryName(_ query: LeagueQuery) -> String {
        let league: String
        if let slug = query.leagueSlug {
            league = isSafeSlug(slug) ? slug : "Unknown league"
        } else {
            league = "All leagues"
        }
        return "\(query.sport.displayName) / \(league)"
    }

    static func endpointName(_ endpoint: ScheduleEndpoint) -> String {
        switch endpoint {
        case .header: "Header"
        case .siteScoreboard: "Scoreboard"
        case .personalized: "Personalized fallback"
        }
    }

    static func outcomeText(_ outcome: ScheduleDiagnosticOutcome) -> String {
        switch outcome {
        case .ok: "OK"
        case .httpStatus(let code): "HTTP \(code)"
        case .timeout: "Timed out"
        case .decode: "Decode failed"
        case .network: "Network failure"
        case .cancelled: "Cancelled"
        }
    }

    private static func durationText(_ duration: Duration, locale: Locale) -> String {
        duration.formatted(
            Duration.UnitsFormatStyle(
                allowedUnits: [.minutes, .seconds, .milliseconds], width: .abbreviated, maximumUnitCount: 2
            ).locale(locale))
    }

    private static func timestampText(_ date: Date, locale: Locale, timeZone: TimeZone) -> String {
        date.formatted(Date.FormatStyle(date: .abbreviated, time: .standard, locale: locale, timeZone: timeZone))
    }

    private static func isSafeSlug(_ slug: String) -> Bool {
        !slug.isEmpty && slug.unicodeScalars.allSatisfy {
            ($0.value >= 0x30 && $0.value <= 0x39) || ($0.value >= 0x41 && $0.value <= 0x5A)
                || ($0.value >= 0x61 && $0.value <= 0x7A) || $0 == "." || $0 == "_" || $0 == "-"
        }
    }
}
