import SwiftUI

/// The in-memory request log on tvOS: the verbose switch, then the entries, newest first, each a highlighted focus stop.
struct TVScheduleLogView: View {
    var tabBarFade: TVTabBarFadeController?
    @Environment(ScheduleStore.self) private var scheduleStore
    @Environment(\.tvSettingsRowHeight) private var height

    var body: some View {
        let locale = Locale.current
        let timeZone = TimeZone.current
        let isVerbose = scheduleStore.verboseRequestLogging
        let entries = scheduleStore.diagnosticLogEntries
        TVSettingsColumn {
            Button {
                scheduleStore.setVerboseRequestLogging(!isVerbose)
            } label: {
                TVSettingsRowLabel(title: ScheduleDiagnosticsPresentation.verboseToggleTitle, value: isVerbose ? "On" : "Off")
            }
            .buttonStyle(TVSettingsRowStyle())
            .accessibilityLabel(ScheduleDiagnosticsPresentation.verboseToggleTitle)
            .accessibilityValue(isVerbose ? "On" : "Off")
            .accessibilityIdentifier("diagnostics-verbose-toggle")
            .modifier(TVSettingsTopRow(tabBarFade: tabBarFade))
            TVSettingsNote(text: ScheduleDiagnosticsPresentation.verboseFooter)
            if isVerbose, let reason = scheduleStore.lastDiscardedPollReason {
                TVSettingsNote(text: ScheduleDiagnosticsPresentation.discardText(reason))
            }
            if entries.isEmpty {
                TVSettingsNote(text: ScheduleDiagnosticsPresentation.noLogEntriesText)
            }
            // Up to 200 entries.
            LazyVStack(spacing: height * 0.22) {
                ForEach(entries) { entry in
                    TVSettingsInfoRow(
                        title: ScheduleDiagnosticsPresentation.logTitle(for: entry),
                        detail: ScheduleDiagnosticsPresentation.logDetail(for: entry, locale: locale) + "\n"
                            + ScheduleDiagnosticsPresentation.logTimestamp(for: entry, locale: locale, timeZone: timeZone))
                }
            }
        }
    }
}
