import SwiftUI

/// Sync diagnostics on tvOS: the phone's sections, rows and copy with focusable rows (no text selection).
/// Reads the injected coordinator only; starts no pass, fetch or write.
///
/// OWNER COPY REVIEW: copy comes from `SyncDiagnosticsPresentation`.
struct TVSyncDiagnosticsView: View {
    @Environment(SyncCoordinator.self) private var coordinator
    @State private var snapshot: SyncDiagnosticsSnapshot?

    var body: some View {
        let locale = Locale.current
        let timeZone = TimeZone.current
        List {
            if let shown = snapshot {
                ForEach(SyncDiagnosticsPresentation.sections(for: shown, locale: locale, timeZone: timeZone)) { section in
                    Section {
                        ForEach(section.rows) { row in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(row.title).font(.headline)
                                Text(row.detail).font(.subheadline).foregroundStyle(.secondary)
                            }
                            .accessibilityElement(children: .combine)
                            .focusable()
                        }
                    } header: {
                        Text(section.title)
                    } footer: {
                        if let footer = section.footer { Text(footer) }
                    }
                }
            } else {
                Text("Loading…").foregroundStyle(.secondary).focusable()
            }
        }
        .navigationTitle(SyncDiagnosticsPresentation.screenTitle)
        .task(id: coordinator.availability) {
            snapshot = await coordinator.diagnosticsSnapshot()
        }
    }
}
