import Foundation

/// Epoch gate between an engine's sinks and the controller. Every full load or stop bumps the epoch, so a sink
/// created for an older engine lifetime can never reach a successor. It has no engine constructor.
@MainActor
final class PlaybackEngineBridge {
    private let receiver: @MainActor (UUID, PlaybackEngineEvent) -> Void
    private var currentAttemptID: UUID?
    private(set) var epoch: UInt64 = 0

    init(receiver: @escaping @MainActor (UUID, PlaybackEngineEvent) -> Void) {
        self.receiver = receiver
    }

    /// Starts a new epoch for `attemptID` and returns it; sinks capture it immutably.
    func begin(attemptID: UUID) -> UInt64 {
        epoch += 1
        currentAttemptID = attemptID
        return epoch
    }

    /// Ends the current epoch; nothing is delivered until the next `begin`.
    func invalidate() {
        epoch += 1
        currentAttemptID = nil
    }

    func isCurrent(_ epoch: UInt64) -> Bool { epoch == self.epoch && currentAttemptID != nil }

    func handle(engineEvent: PlaybackEngineEvent, epoch: UInt64) {
        guard isCurrent(epoch), let attemptID = currentAttemptID else { return }
        receiver(attemptID, engineEvent)
    }
}
