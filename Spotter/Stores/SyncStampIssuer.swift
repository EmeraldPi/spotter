import CloudSync
import Foundation

/// Issues the stamps of secret records for ONE device, from a hybrid clock resumed above everything this device
/// has issued or applied (the persisted `SecretSyncState` watermarks and the engine's last stamp). The engine's
/// own stamps come from its private clock; secret-record stamps are only ever compared with other secret-record
/// stamps, so the two streams never meet.
actor SyncStampIssuer {
    private var clock: HybridClock
    private let now: @Sendable () -> Date

    init(now: @escaping @Sendable () -> Date = { Date() }) {
        self.now = now
        clock = HybridClock(device: .new(), last: nil)
    }

    /// Called once the engine has saved its state (so the `DeviceID` is stable on disk).
    func configure(device: DeviceID, floor: SyncStamp?) {
        clock = HybridClock(device: device, last: floor)
    }

    func next() -> SyncStamp {
        clock.tick(now: now())
    }
}
