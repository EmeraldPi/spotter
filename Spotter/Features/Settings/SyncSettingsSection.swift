import CloudSync
import SwiftUI

/// The iCloud section of Settings: the sync toggle, a status footer and quiet conflict rows. No alerts.
///
/// The toggle binds to the coordinator's `isEnabled` (a request that cannot be applied leaves it unchanged), never
/// to optimistic state of its own.
///
/// OWNER COPY REVIEW: copy comes from `SyncStatusPresentation`.
struct SyncSettingsSection: View {
    @Environment(SyncCoordinator.self) private var coordinator
    @Environment(SourcesStore.self) private var sourcesStore
    /// Demo only (DEBUG): a FIXED state shown instead of the coordinator's. It never changes: taps reach the inert
    /// demo coordinator, so the picture stays as captured (the tvOS demo, unlike this one, applies clicks to its own
    /// local copy). Always nil in Release.
    let demo: SyncSettingsSnapshot?

    init(demo: SyncSettingsSnapshot? = nil) {
        self.demo = demo
    }

    var body: some View {
        let state = demo ?? SyncSettingsSnapshot(
            isEnabled: coordinator.isEnabled, availability: coordinator.availability, conflicts: coordinator.conflicts)
        Section {
            Toggle(SyncStatusPresentation.toggleTitle, isOn: Binding(
                get: { state.isEnabled },
                set: { newValue in Task { await coordinator.setEnabled(newValue) } }))
                .accessibilityValue(SyncStatusPresentation.toggleValue(isOn: state.isEnabled))
            ForEach(state.conflicts) { conflict in
                SyncConflictRow(
                    conflict: conflict,
                    sourceName: sourcesStore.sources.first { $0.id == conflict.sourceID }?.name,
                    useOther: { Task { await coordinator.resolve(conflict, useOther: true) } },
                    keep: { Task { await coordinator.resolve(conflict, useOther: false) } })
            }
        } header: {
            Text("iCloud")
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                Text(SyncStatusPresentation.footer(availability: state.availability))
                if state.availability == .disabled { Text(SyncStatusPresentation.offNote) }
            }
        }
    }
}

#if DEBUG
#Preview("iCloud – conflict") {
    List { SyncSettingsSection(demo: SyncPreviewData.snapshot(for: .conflict)) }
        .environment(SyncPreviewData.coordinator())
        .environment(PreviewData.demoSourcesStore())
}

#Preview("iCloud – unavailable, dark") {
    List { SyncSettingsSection(demo: SyncPreviewData.snapshot(for: .unavailable)) }
        .environment(SyncPreviewData.coordinator())
        .environment(PreviewData.demoSourcesStore())
        .preferredColorScheme(.dark)
}

#Preview("iCloud – off, large text") {
    List { SyncSettingsSection(demo: SyncPreviewData.snapshot(for: .off)) }
        .environment(SyncPreviewData.coordinator())
        .environment(PreviewData.demoSourcesStore())
        .dynamicTypeSize(.accessibility3)
}
#endif
