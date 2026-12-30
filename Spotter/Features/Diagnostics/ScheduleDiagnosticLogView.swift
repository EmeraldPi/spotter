import SwiftUI

/// The in-memory request log, newest first, with the verbose switch that decides what it records.
struct ScheduleDiagnosticLogView: View {
    @Environment(ScheduleStore.self) private var scheduleStore

    var body: some View {
        let locale = Locale.current
        let timeZone = TimeZone.current
        let entries = scheduleStore.diagnosticLogEntries
        List {
            Section {
                Toggle(
                    ScheduleDiagnosticsPresentation.verboseToggleTitle,
                    isOn: Binding(
                        get: { scheduleStore.verboseRequestLogging },
                        set: { scheduleStore.setVerboseRequestLogging($0) }))
            } footer: {
                Text(ScheduleDiagnosticsPresentation.verboseFooter)
            }
            Section {
                if scheduleStore.verboseRequestLogging, let reason = scheduleStore.lastDiscardedPollReason {
                    Text(ScheduleDiagnosticsPresentation.discardText(reason))
                }
                if entries.isEmpty {
                    Text(ScheduleDiagnosticsPresentation.noLogEntriesText).foregroundStyle(.secondary)
                }
                ForEach(entries) { entry in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(ScheduleDiagnosticsPresentation.logTitle(for: entry)).font(.headline)
                        Text(ScheduleDiagnosticsPresentation.logDetail(for: entry, locale: locale)).font(.subheadline)
                        Text(ScheduleDiagnosticsPresentation.logTimestamp(for: entry, locale: locale, timeZone: timeZone))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    .textSelection(.enabled)
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .navigationTitle(ScheduleDiagnosticsPresentation.activityLogTitle)
        .navigationBarTitleDisplayMode(.inline)
    }
}
