import ESPNClient
import Foundation
import SpotterModels

/// Pure projection of typed diagnostics into display strings. Only typed/sanitized fields are used; no Error, URL or
/// query object is ever interpolated.
enum ScheduleDiagnosticsPresentation {
    static let screenTitle = "Diagnostics"
    static let scheduleFeedsTitle = "Schedule Feeds"
    static let liveScoresTitle = "Live Scores"
    static let activityLogTitle = "Activity Log"
    static let noDiagnosticsText = "No schedule diagnostics yet."
    static let noLogEntriesText = "No log entries yet."
    static let verboseToggleTitle = "Verbose request logging"
    static let verboseFooter =
        "Summary logs are always on. Verbose mode adds request attempts and retries. Turning it off removes request details. Logs stay on this device and are cleared when Spotter restarts."

    static func discardText(_ reason: ScheduleStore.DiscardedPollReason) -> String {
        switch reason {
        case .cancelled: "Last discarded poll: cancelled"
        case .supersededByFullRefresh: "Last discarded poll: superseded by a full refresh"
        }
    }

    /// Nil until the first check finishes.
    static func overview(
        full: ScheduleFetchReport?, poll: ScheduleFetchReport?, games: [Game], locale: Locale, timeZone: TimeZone
    ) -> ScheduleDiagnosticsOverview? {
        guard full != nil || poll != nil else { return nil }
        let names = Dictionary(games.map { ($0.league.id, $0.league.name) }, uniquingKeysWith: { first, _ in first })
        let schedule = full.map { feeds(for: $0, leagueNames: names, locale: locale, timeZone: timeZone) } ?? []
        let live = poll.map { feeds(for: $0, leagueNames: names, locale: locale, timeZone: timeZone) } ?? []
        let all = schedule + live
        let failed = all.count { $0.status == .failed }
        let recovered = all.count { $0.status == .recovered }

        let headline: String
        let status: ScheduleDiagnosticFeed.Status
        if failed > 0 {
            (headline, status) = (failed == 1 ? "1 feed failed" : "\(failed) feeds failed", .failed)
        } else if recovered > 0 {
            (headline, status) = (recovered == 1 ? "1 feed used its backup" : "\(recovered) feeds used their backup", .recovered)
        } else {
            (headline, status) = ("All feeds working", .ok)
        }
        var detail = "No full refresh yet"
        if let full {
            detail = [
                "Last full refresh: \(timestampText(full.timestamp, locale: locale, timeZone: timeZone))",
                gamesText(schedule.reduce(0) { $0 + $1.gameCount }), durationText(full.duration, locale: locale),
            ].joined(separator: " · ")
        }
        return ScheduleDiagnosticsOverview(
            headline: headline, detail: detail, status: status, scheduleFeeds: schedule, liveFeeds: live,
            liveDetail: poll.map { "Last update: \(timestampText($0.timestamp, locale: locale, timeZone: timeZone))" })
    }

    /// One line for a whole group of feeds.
    static func groupSummary(_ feeds: [ScheduleDiagnosticFeed]) -> String {
        let failed = feeds.count { $0.status == .failed }
        if failed > 0 { return "\(failed) of \(feeds.count) failed" }
        let recovered = feeds.count { $0.status == .recovered }
        return recovered > 0 ? "\(recovered) used backup" : "\(feeds.count) OK"
    }

    /// The report's feeds, problems first, otherwise in request order. A backup query joins the feed it stood in for.
    static func feeds(
        for report: ScheduleFetchReport, leagueNames: [String: String], locale: Locale, timeZone: TimeZone
    ) -> [ScheduleDiagnosticFeed] {
        var groups: [(main: ScheduleQueryDiagnostic, backup: ScheduleQueryDiagnostic?)] = []
        for query in report.queries {
            if query.query.endpoint == .personalized,
                let index = groups.firstIndex(where: {
                    $0.backup == nil && $0.main.query.endpoint != .personalized && $0.main.query.sport == query.query.sport
                        && $0.main.query.leagueSlug == query.query.leagueSlug
                })
            {
                groups[index].backup = query
            } else {
                groups.append((query, nil))
            }
        }
        var seen: [String: Int] = [:]
        let feeds = groups.map { main, backup in
            let key = [
                report.kind == .poll ? "live" : "full", main.query.sport.rawValue, main.query.leagueSlug ?? "*",
                endpointName(main.query.endpoint),
            ].joined(separator: "/")
            seen[key, default: 0] += 1
            let status: ScheduleDiagnosticFeed.Status =
                main.outcome == .ok ? .ok : backup?.outcome == .ok ? .recovered : .failed
            let gameCount = max(main.gameCount, backup?.gameCount ?? 0)
            let targets = main.matchedTargetCount + main.missingTargetCount + main.failedTargetCount
            let summary: String
            switch status {
            case .failed: summary = outcomeText(main.outcome)
            case .recovered: summary = "\(gamesText(gameCount)) · Backup"
            case .ok:
                summary = report.kind == .poll && targets > 0
                    ? "\(main.matchedTargetCount) of \(targets) updated" : gamesText(gameCount)
            }
            return ScheduleDiagnosticFeed(
                id: "\(key)/\(seen[key] ?? 1)", title: feedTitle(main.query, leagueNames: leagueNames), status: status,
                summary: summary, gameCount: gameCount,
                parts: [main, backup].compactMap { $0 }.map {
                    ScheduleDiagnosticPart(
                        title: endpointName($0.query.endpoint),
                        facts: facts(for: $0, in: report, locale: locale, timeZone: timeZone))
                })
        }
        return [ScheduleDiagnosticFeed.Status.failed, .recovered, .ok].flatMap { status in feeds.filter { $0.status == status } }
    }

    static func facts(
        for query: ScheduleQueryDiagnostic, in report: ScheduleFetchReport, locale: Locale, timeZone: TimeZone
    ) -> [ScheduleDiagnosticFact] {
        var facts = [
            ScheduleDiagnosticFact(label: "Result", value: outcomeText(query.outcome)),
            ScheduleDiagnosticFact(label: "Games", value: "\(query.gameCount)"),
        ]
        let targets = query.matchedTargetCount + query.missingTargetCount + query.failedTargetCount
        if report.kind == .poll, targets > 0 {
            facts.append(ScheduleDiagnosticFact(
                label: "Live games",
                value: "\(query.matchedTargetCount) updated · \(query.missingTargetCount) missing · \(query.failedTargetCount) failed"))
        }
        facts += [
            ScheduleDiagnosticFact(label: "Duration", value: durationText(query.duration, locale: locale)),
            ScheduleDiagnosticFact(label: "Finished", value: timestampText(query.timestamp, locale: locale, timeZone: timeZone)),
        ]
        if let start = report.startedAt, let published = query.publishedAt {
            let delay = Duration.milliseconds(Int(published.timeIntervalSince(start) * 1000))
            facts.append(ScheduleDiagnosticFact(label: "Shown in app after", value: durationText(delay, locale: locale)))
        }
        facts += [
            ScheduleDiagnosticFact(label: "Requests", value: "\(query.requestCount)"),
            ScheduleDiagnosticFact(label: "Attempts per URL", value: "\(query.attemptsUsed)"),
        ]
        facts += query.attempts.map { attempt in
            ScheduleDiagnosticFact(
                label: "Request \(attempt.urlIndex + 1), attempt \(attempt.attempt)",
                value: [
                    outcomeText(attempt.outcome), durationText(attempt.duration, locale: locale),
                    attempt.request?.text ?? ScheduleRequestLabel.unavailableText,
                ].joined(separator: " · "))
        }
        return facts
    }

    /// A reader's name for the feed: the league name when known, the sport for sport-wide discovery.
    static func feedTitle(_ query: LeagueQuery, leagueNames: [String: String]) -> String {
        guard let slug = query.leagueSlug else { return query.sport.displayName }
        guard isSafeSlug(slug) else { return "Unknown league" }
        return leagueNames["\(query.sport.rawValue)/\(slug)"] ?? catalogNames[slug] ?? slug
    }

    /// Names for the always-requested leagues, which may have no games to take a name from.
    private static let catalogNames = [
        "nfl": "NFL", "college-football": "College Football", "nba": "NBA", "wnba": "WNBA",
        "mens-college-basketball": "Men's College Basketball", "womens-college-basketball": "Women's College Basketball",
    ]

    private static func gamesText(_ count: Int) -> String {
        switch count {
        case 0: "No games"
        case 1: "1 game"
        default: "\(count) games"
        }
    }

    static func logTitle(for entry: ScheduleDiagnosticLogEntry) -> String {
        switch entry.event {
        case .queryFinished(let query): queryName(query.query)
        case .attemptFinished(let attempt): queryName(attempt.query)
        case .retryScheduled(let query, _, _): queryName(query)
        }
    }

    static func logDetail(for entry: ScheduleDiagnosticLogEntry, locale: Locale) -> String {
        let parts: [String]
        switch entry.event {
        case .queryFinished(let query):
            // Only the backup names its endpoint, so the two "All leagues" entries differ.
            parts = (query.query.endpoint == .personalized ? [endpointName(.personalized)] : []) + [
                outcomeText(query.outcome), "Games: \(query.gameCount)", "Attempts per URL: \(query.attemptsUsed)",
                durationText(query.duration, locale: locale),
            ]
        case .attemptFinished(let attempt):
            parts = [
                "Request \(attempt.urlIndex + 1)", "Attempt \(attempt.attempt)", outcomeText(attempt.outcome),
                durationText(attempt.duration, locale: locale),
                attempt.request?.text ?? ScheduleRequestLabel.unavailableText,
            ]
        case .retryScheduled(_, let urlIndex, _):
            parts = ["Request \(urlIndex + 1)", "Retrying once in 2 seconds"]
        }
        return parts.joined(separator: " · ")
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
