import SwiftUI

/// Schedule diagnostics on tvOS: the phone's sections, rows and copy with focusable rows (no text selection) and the verbose
/// toggle. Reads the injected store only; starts no fetch and offers no refresh.
struct TVScheduleDiagnosticsView: View {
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
                        .accessibilityElement(children: .combine)
                        .focusable()
                    }
                } else {
                    Text(ScheduleDiagnosticsPresentation.noDiagnosticsText).foregroundStyle(.secondary).focusable()
                }
            } header: {
                Text(ScheduleDiagnosticsPresentation.lastCheckTitle)
            } footer: {
                Text(ScheduleDiagnosticsPresentation.lastCheckCaption)
            }

            Section(ScheduleDiagnosticsPresentation.recentLogsTitle) {
                if scheduleStore.verboseRequestLogging, let reason = scheduleStore.lastDiscardedPollReason {
                    Text(ScheduleDiagnosticsPresentation.discardText(reason)).focusable()
                }
                let entries = scheduleStore.diagnosticLogEntries
                if entries.isEmpty {
                    Text(ScheduleDiagnosticsPresentation.noLogEntriesText).foregroundStyle(.secondary).focusable()
                } else {
                    ForEach(entries) { entry in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(ScheduleDiagnosticsPresentation.logTimestamp(for: entry, locale: locale, timeZone: timeZone))
                                .font(.caption).foregroundStyle(.secondary)
                            Text(ScheduleDiagnosticsPresentation.logLine(for: entry, locale: locale, timeZone: timeZone))
                                .font(.footnote.monospaced())
                        }
                        .accessibilityElement(children: .combine)
                        .focusable()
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
                    .accessibilityIdentifier("diagnostics-verbose-toggle")
            } footer: {
                Text(ScheduleDiagnosticsPresentation.verboseFooter)
            }
        }
        .navigationTitle(ScheduleDiagnosticsPresentation.screenTitle)
    }
}
