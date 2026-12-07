import Foundation

/// A FIFO async mutex for the coordinator's sync passes: each trigger's engine call AND the application of its
/// outcome to the local stores form one critical section, so outcomes are applied in the order the engine
/// produced them.
@MainActor
final class SyncSerialGate {
    private var locked = false
    private var waiters: [CheckedContinuation<Void, Never>] = []
    /// Test seam: how many operations are parked behind the holder.
    var waitingCount: Int { waiters.count }

    func run<T>(_ body: () async -> T) async -> T {
        if locked {
            await withCheckedContinuation { waiters.append($0) }
        } else {
            locked = true
        }
        let result = await body()
        if waiters.isEmpty { locked = false } else { waiters.removeFirst().resume() }
        return result
    }
}
