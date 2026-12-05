import SwiftUI

/// Sync diagnostics: a read-only, redacted picture of sync state for the stuck-on-"Syncing…" question.
/// Reads the injected coordinator only; starts no pass, fetch or write.
///
/// OWNER COPY REVIEW: copy comes from `SyncDiagnosticsPresentation`.
struct SyncDiagnosticsView: View {
    @Environment(SyncCoordinator.self) private var coordinator
    /// Demo only (DEBUG): a FIXED snapshot shown instead of the coordinator's. Always nil in Release.
    let demo: SyncDiagnosticsSnapshot?

    @State private var snapshot: SyncDiagnosticsSnapshot?

    init(demo: SyncDiagnosticsSnapshot? = nil) {
        self.demo = demo
    }

    var body: some View {
        let locale = Locale.current
        let timeZone = TimeZone.current
        List {
            if let shown = demo ?? snapshot {
                ForEach(SyncDiagnosticsPresentation.sections(for: shown, locale: locale, timeZone: timeZone)) { section in
                    Section {
                        ForEach(section.rows) { row in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(row.title).font(.headline)
                                Text(row.detail).font(.subheadline).foregroundStyle(.secondary)
                            }
                            .textSelection(.enabled)
                            .accessibilityElement(children: .combine)
                        }
                    } header: {
                        Text(section.title)
                    } footer: {
                        if let footer = section.footer { Text(footer) }
                    }
                }
            } else {
                Text("Loading…").foregroundStyle(.secondary)
            }
        }
        .navigationTitle(SyncDiagnosticsPresentation.screenTitle)
        .navigationBarTitleDisplayMode(.inline)
        .task(id: coordinator.availability) {
            if demo == nil { snapshot = await coordinator.diagnosticsSnapshot() }
        }
    }
}

#if DEBUG
#Preview("Sync diagnostics – waiting on first handshake") {
    NavigationStack { SyncDiagnosticsView(demo: SyncPreviewData.diagnosticsSnapshot(for: .syncing)) }
        .environment(SyncPreviewData.coordinator())
}

#Preview("Sync diagnostics – up to date") {
    NavigationStack { SyncDiagnosticsView(demo: SyncPreviewData.diagnosticsSnapshot(for: .upToDate)) }
        .environment(SyncPreviewData.coordinator())
        .preferredColorScheme(.dark)
}

#Preview("Sync diagnostics – fetch failed, large text") {
    NavigationStack { SyncDiagnosticsView(demo: SyncPreviewData.diagnosticsSnapshot(for: .fetchFailed)) }
        .environment(SyncPreviewData.coordinator())
        .dynamicTypeSize(.accessibility3)
}
#endif
