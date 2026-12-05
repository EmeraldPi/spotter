import CloudSync
import SwiftUI

/// The iCloud section of tvOS Settings. Every row is a focus stop (the remote cannot reach plain text), and no row uses
/// `LabeledContent` (on tvOS it prefixed child accessibility labels):
/// - the toggle is ONE bordered button named "Sync with iCloud" whose accessibility value is On/Off; only a click flips it
///   (focus never does), and only the label text changes, never the view, so focus stays on it;
/// - each conflict is a full-width focus section with "Use ‘…’" / "Keep" buttons;
/// - the footer is a focusable row.
/// No alerts. The toggle reads the coordinator back (`TVSyncSectionModel`), never optimistic state of its own.
///
/// OWNER COPY REVIEW: copy comes from the shared `SyncStatusPresentation`.
struct TVSyncSection: View {
    @Environment(SyncCoordinator.self) private var coordinator
    @Environment(SourcesStore.self) private var sourcesStore
    @State private var model: TVSyncSectionModel

    /// `demo` is DEBUG-only (`-SpotterSyncDemo`): a fixed snapshot the section mutates locally. Always nil in Release.
    init(demo: SyncSettingsSnapshot? = nil) {
        _model = State(initialValue: TVSyncSectionModel(demo: demo))
    }

    var body: some View {
        let state = model.state(live: coordinator)
        Section {
            Button {
                Task { await model.toggle(live: coordinator) }
            } label: {
                HStack {
                    Text(SyncStatusPresentation.toggleTitle)
                    Spacer()
                    Text(SyncStatusPresentation.toggleValue(isOn: state.isEnabled))
                }
            }
            .buttonStyle(.bordered)
            .accessibilityLabel(SyncStatusPresentation.toggleTitle)
            .accessibilityValue(SyncStatusPresentation.toggleValue(isOn: state.isEnabled))
            .accessibilityIdentifier("sync-toggle")
            ForEach(state.conflicts) { conflict in
                TVSyncConflictRow(
                    conflict: conflict,
                    sourceName: sourcesStore.sources.first { $0.id == conflict.sourceID }?.name,
                    useOther: { Task { await model.resolve(conflict, useOther: true, live: coordinator) } },
                    keep: { Task { await model.resolve(conflict, useOther: false, live: coordinator) } })
            }
            Text(Self.footerText(for: state))
                .foregroundStyle(.secondary)
                // Full width so Down from the trailing "Keep" button reaches it (a narrow row is skipped geometrically).
                .frame(maxWidth: .infinity, alignment: .leading)
                .focusable()
                .accessibilityIdentifier("sync-footer")
        } header: {
            Text("iCloud")
        }
    }

    /// The status footer, plus the "turning sync off keeps your data" note while off.
    static func footerText(for state: SyncSettingsSnapshot) -> String {
        var text = SyncStatusPresentation.footer(availability: state.availability)
        if state.availability == .disabled { text += " " + SyncStatusPresentation.offNote }
        return text
    }
}
