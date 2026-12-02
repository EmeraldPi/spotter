import CloudSync
import Foundation

/// What the tvOS iCloud section shows and does. Live: it reads the coordinator and forwards requests to it (a request that
/// cannot be applied leaves the coordinator's state, and so the section, unchanged: no optimistic state). Demo (DEBUG
/// `-SpotterSyncDemo`, always nil in Release): it starts from a fixed snapshot and applies clicks to that snapshot only, so
/// the remote can exercise the flip and "Use" without any adapter, iCloud or Keychain access.
@MainActor @Observable
final class TVSyncSectionModel {
    private var demoState: SyncSettingsSnapshot?
    /// The demo's fixed "now": a wall-clock instant would make the demo's text drift from run to run.
    private static let demoInstant = Date(timeIntervalSince1970: 1_800_000_000)

    init(demo: SyncSettingsSnapshot?) {
        demoState = demo
    }

    func state(live coordinator: SyncCoordinator) -> SyncSettingsSnapshot {
        demoState ?? SyncSettingsSnapshot(
            isEnabled: coordinator.isEnabled, availability: coordinator.availability, conflicts: coordinator.conflicts)
    }

    func toggle(live coordinator: SyncCoordinator) async {
        if var demo = demoState {
            demo.isEnabled.toggle()
            demo.availability = demo.isEnabled ? .upToDate(Self.demoInstant) : .disabled
            demoState = demo
        } else {
            await coordinator.setEnabled(!coordinator.isEnabled)
        }
    }

    func resolve(_ conflict: SyncConflict, useOther: Bool, live coordinator: SyncCoordinator) async {
        if var demo = demoState {
            demo.conflicts.removeAll { $0.id == conflict.id }
            demoState = demo
        } else {
            await coordinator.resolve(conflict, useOther: useOther)
        }
    }
}
