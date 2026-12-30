import SwiftUI

/// Pushed inside Settings' single stack: is the schedule healthy, and if not, which feed is failing? Every feed opens its own
/// details; the log is a separate screen. Reads the injected store only; starts no fetch and offers no refresh.
struct ScheduleDiagnosticsView: View {
    @Environment(ScheduleStore.self) private var scheduleStore

    var body: some View {
        let overview = ScheduleDiagnosticsPresentation.overview(
            full: scheduleStore.lastFullReport, poll: scheduleStore.lastPollReport, games: scheduleStore.games,
            locale: .current, timeZone: .current)
        List {
            if let overview {
                Section {
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(overview.headline).font(.headline)
                            Text(overview.detail).font(.subheadline).foregroundStyle(.secondary)
                        }
                    } icon: {
                        ScheduleDiagnosticStatusIcon(status: overview.status)
                    }
                    .accessibilityElement(children: .combine)
                }
                if !overview.scheduleFeeds.isEmpty {
                    Section(ScheduleDiagnosticsPresentation.scheduleFeedsTitle) {
                        ForEach(overview.scheduleFeeds) { ScheduleDiagnosticFeedLink(feed: $0) }
                    }
                }
                if !overview.liveFeeds.isEmpty {
                    Section {
                        ForEach(overview.liveFeeds) { ScheduleDiagnosticFeedLink(feed: $0) }
                    } header: {
                        Text(ScheduleDiagnosticsPresentation.liveScoresTitle)
                    } footer: {
                        if let detail = overview.liveDetail { Text(detail) }
                    }
                }
            } else {
                Section {
                    Text(ScheduleDiagnosticsPresentation.noDiagnosticsText).foregroundStyle(.secondary)
                }
            }
            Section {
                NavigationLink(value: SettingsRoute.diagnosticLog) {
                    Label(ScheduleDiagnosticsPresentation.activityLogTitle, systemImage: "list.bullet.rectangle")
                }
                .badge(scheduleStore.diagnosticLogEntries.count)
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
