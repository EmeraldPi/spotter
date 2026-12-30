import ESPNClient
import Foundation
@testable import Spotter

/// Everything the Diagnostics screens draw, flattened for assertions.
extension ScheduleDiagnosticsPresentation {
    static func logLine(for entry: ScheduleDiagnosticLogEntry, locale: Locale, timeZone: TimeZone) -> String {
        logTitle(for: entry) + " · " + logDetail(for: entry, locale: locale)
    }

    /// One "label: value" list per query, led by the endpoint name.
    static func rows(for report: ScheduleFetchReport, locale: Locale, timeZone: TimeZone) -> [(title: String, details: [String])] {
        report.queries.map { query in
            let facts = facts(for: query, in: report, locale: locale, timeZone: timeZone)
            return (queryName(query.query), [endpointName(query.query.endpoint)] + facts.map { "\($0.label): \($0.value)" })
        }
    }
}
