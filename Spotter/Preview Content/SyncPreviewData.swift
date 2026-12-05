#if DEBUG
import CloudSync
import Foundation

/// Fixed iCloud sync states for DEBUG demos and previews. Never touches iCloud, the Keychain or the network:
/// the coordinator is the inert one over an in-memory cloud, and the section shows these values instead of its state.
@MainActor
enum SyncPreviewData {
    static let conflict = SyncConflict(
        sourceID: PreviewData.demoSourceA.id, field: .xtreamServer,
        kept: SyncConflict.displayServer(URL(string: "http://demo.invalid:8080/get.php?username=demo&password=hunter2")),
        other: SyncConflict.displayServer(URL(string: "https://panel.example.com/player_api.php")),
        detectedAt: Date(timeIntervalSince1970: 1_800_000_000))

    /// The demo's fixed instant (never the wall clock), so captures and tests read the same on every run.
    static let demoInstant = Date(timeIntervalSince1970: 1_800_000_000)

    static func snapshot(for scenario: SyncDemoArgument.Scenario) -> SyncSettingsSnapshot {
        switch scenario {
        case .conflict:
            SyncSettingsSnapshot(isEnabled: true, availability: .upToDate(demoInstant.addingTimeInterval(-300)), conflicts: [conflict])
        case .unavailable:
            SyncSettingsSnapshot(isEnabled: true, availability: .unavailable, conflicts: [])
        case .quota:
            SyncSettingsSnapshot(isEnabled: true, availability: .problem(.quotaExceeded), conflicts: [])
        case .off:
            SyncSettingsSnapshot(isEnabled: false, availability: .disabled, conflicts: [])
        }
    }

    static func coordinator() -> SyncCoordinator {
        SyncCoordinator.disabled(
            preferences: PreviewData.preferencesStore(PreviewData.preferences),
            sources: PreviewData.demoSourcesStore(), matches: PreviewData.matchStore())
    }
}
#endif
