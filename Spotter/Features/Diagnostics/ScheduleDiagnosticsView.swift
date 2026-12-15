import SwiftUI

/// Pushed inside Settings' single stack. Reads the injected store only; starts no fetch and offers no refresh.
struct ScheduleDiagnosticsView: View {
    @Environment(ScheduleStore.self) private var scheduleStore

    var body: some View {
        let locale = Locale.current
        let timeZone = TimeZone.current
        List {
            Section {
                if let report = scheduleStore.lastFetchReport {
                    ForEach(ScheduleDiagnosticsPresentation.rows(
                        for: report, locale: locale, timeZone: timeZone, verbose: scheduleStore.verboseRequestLogging
                    )) { row in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(row.title).font(.headline)
                            ForEach(Array(row.details.enumerated()), id: \.offset) { _, line in
                                Text(line).font(.subheadline).foregroundStyle(.secondary)
                            }
                        }
                        .textSelection(.enabled)
                        .accessibilityElement(children: .combine)
                    }
                } else {
                    Text(ScheduleDiagnosticsPresentation.noDiagnosticsText).foregroundStyle(.secondary)
                }
            } header: {
                Text(ScheduleDiagnosticsPresentation.lastCheckTitle)
            } footer: {
                Text(ScheduleDiagnosticsPresentation.lastCheckCaption)
            }

            Section(ScheduleDiagnosticsPresentation.recentLogsTitle) {
                if scheduleStore.verboseRequestLogging, let reason = scheduleStore.lastDiscardedPollReason {
                    Text(ScheduleDiagnosticsPresentation.discardText(reason))
                }
                let entries = scheduleStore.diagnosticLogEntries
                if entries.isEmpty {
                    Text(ScheduleDiagnosticsPresentation.noLogEntriesText).foregroundStyle(.secondary)
                } else {
                    ForEach(entries) { entry in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(ScheduleDiagnosticsPresentation.logTimestamp(for: entry, locale: locale, timeZone: timeZone))
                                .font(.caption).foregroundStyle(.secondary)
                            Text(ScheduleDiagnosticsPresentation.logLine(for: entry, locale: locale, timeZone: timeZone))
                                .font(.footnote.monospaced())
                        }
                        .textSelection(.enabled)
                        .accessibilityElement(children: .combine)
                    }
                }
            }

            Section {
                Toggle(
                    ScheduleDiagnosticsPresentation.verboseToggleTitle,
                    isOn: Binding(
                        get: { scheduleStore.verboseRequestLogging },
                        set: { scheduleStore.setVerboseRequestLogging($0) }))
                    .accessibilityValue(scheduleStore.verboseRequestLogging ? "On" : "Off")
            } footer: {
                Text(ScheduleDiagnosticsPresentation.verboseFooter)
            }
        }
        .navigationTitle(ScheduleDiagnosticsPresentation.screenTitle)
        .navigationBarTitleDisplayMode(.inline)
    }
}

#if DEBUG
import ESPNClient
import SpotterModels

@MainActor
private enum DiagnosticsPreviewFixtures {
    static func store() -> ScheduleStore {
        let store = PreviewData.scheduleStore()
        let when = Date(timeIntervalSince1970: 1_800_000_000)
        let soccer = LeagueQuery(sport: .soccer, leagueSlug: nil)
        let nba = LeagueQuery(sport: .basketball, leagueSlug: "nba")
        let tennis = LeagueQuery(sport: .tennis, leagueSlug: nil)
        let attempt = ScheduleAttemptDiagnostic(
            query: soccer, urlIndex: 0, attempt: 1,
            request: ScheduleRequestLabel(
                url: URL(string: "https://site.web.api.espn.com/apis/v2/scoreboard/header?sport=soccer&dates=20261121-20261122")!,
                query: soccer),
            outcome: .httpStatus(502), duration: .milliseconds(850), gameCount: 0, timestamp: when)
        let soccerDone = ScheduleQueryDiagnostic(
            query: soccer, outcome: .httpStatus(502), attemptsUsed: 2, requestCount: 1, duration: .seconds(3),
            gameCount: 0, timestamp: when, attempts: [attempt])
        let nbaDone = ScheduleQueryDiagnostic(
            query: nba, outcome: .ok, attemptsUsed: 1, requestCount: 1, duration: .milliseconds(420), gameCount: 9,
            timestamp: when, attempts: [])
        let tennisDone = ScheduleQueryDiagnostic(
            query: tennis, outcome: .timeout, attemptsUsed: 2, requestCount: 2, duration: .seconds(32), gameCount: 4,
            timestamp: when, attempts: [])
        store.seedDiagnosticsForPreview(
            report: ScheduleFetchReport(queries: [soccerDone, nbaDone, tennisDone], timestamp: when, duration: .seconds(32)),
            events: [
                .attemptFinished(attempt), .retryScheduled(query: soccer, urlIndex: 0, timestamp: when),
                .queryFinished(nbaDone), .queryFinished(soccerDone),
            ])
        return store
    }
}

#Preview("Diagnostics – empty") {
    NavigationStack { ScheduleDiagnosticsView() }
        .environment(PreviewData.scheduleStore())
}

#Preview("Diagnostics – report, verbose, large text") {
    NavigationStack { ScheduleDiagnosticsView() }
        .environment(DiagnosticsPreviewFixtures.store())
        .dynamicTypeSize(.accessibility3)
}

#Preview("Diagnostics – fallback recovered") {
    NavigationStack { ScheduleDiagnosticsView() }
        .environment(GhostGuardPreviewData.diagnosticsStore(.recovered))
}

#Preview("Diagnostics – fallback empty") {
    NavigationStack { ScheduleDiagnosticsView() }
        .environment(GhostGuardPreviewData.diagnosticsStore(.empty))
}

#Preview("Diagnostics – both legs failed") {
    NavigationStack { ScheduleDiagnosticsView() }
        .environment(GhostGuardPreviewData.diagnosticsStore(.bothFailed))
        .dynamicTypeSize(.accessibility3)
}

#Preview("Diagnostics – report, dark") {
    NavigationStack { ScheduleDiagnosticsView() }
        .environment(DiagnosticsPreviewFixtures.store())
        .preferredColorScheme(.dark)
}
#endif
