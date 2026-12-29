import CloudSync
import SwiftUI

/// The iCloud screen's rows on tvOS. Every row is a focus stop (the remote cannot reach plain text), and no row uses
/// `LabeledContent` (on tvOS it prefixed child accessibility labels):
/// - the toggle is ONE capsule button named "Sync with iCloud" whose accessibility value is On/Off; only a click flips it
///   (focus never does), and only the value text changes, never the view, so focus stays on it;
/// - each conflict is a full-width focus section with "Use ‘…’" / "Keep" buttons;
/// - the status footer is a focusable note.
/// No alerts. The toggle reads the coordinator back (`TVSyncSectionModel`), never optimistic state of its own. The model is
/// owned by `TVSettingsView`, so the root row's On/Off summary reads the same state.
///
/// OWNER COPY REVIEW: copy comes from the shared `SyncStatusPresentation`.
struct TVSyncSection: View {
    @Environment(SyncCoordinator.self) private var coordinator
    @Environment(SourcesStore.self) private var sourcesStore
    let model: TVSyncSectionModel

    var body: some View {
        let state = model.state(live: coordinator)
        Button {
            Task { await model.toggle(live: coordinator) }
        } label: {
            TVSettingsRowLabel(
                title: SyncStatusPresentation.toggleTitle, value: SyncStatusPresentation.toggleValue(isOn: state.isEnabled))
        }
        .buttonStyle(TVSettingsRowStyle())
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
        TVSettingsNote(text: Self.footerText(for: state))
            .accessibilityIdentifier("sync-footer")
    }

    /// The status footer, plus the "turning sync off keeps your data" note while off.
    static func footerText(for state: SyncSettingsSnapshot) -> String {
        var text = SyncStatusPresentation.footer(availability: state.availability)
        if state.availability == .disabled { text += " " + SyncStatusPresentation.offNote }
        return text
    }
}
