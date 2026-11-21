import Foundation

/// Test-only manual clock for the schedule retry delay. No wall-clock waiting: `sleep` suspends until
/// `advance(by:)` moves `now` past its deadline (or the sleeping task is cancelled). With
/// `autoAdvance` the sleep records itself, advances `now` and returns immediately, still honouring
/// cancellation.
actor ScheduleTestClock {
    private struct Waiter {
        let deadline: Duration
        let continuation: CheckedContinuation<Void, any Error>
    }

    private struct Observer {
        let count: Int
        let continuation: CheckedContinuation<Void, Never>
    }

    private let autoAdvance: Bool
    private var waiters: [UUID: Waiter] = [:]
    private var observers: [UUID: Observer] = [:]

    private(set) var now: Duration = .zero
    /// Every duration passed to `sleep`, in call order (including cancelled sleeps).
    private(set) var sleeps: [Duration] = []

    init(autoAdvance: Bool = false) {
        self.autoAdvance = autoAdvance
    }

    var pendingSleepCount: Int { waiters.count }

    func sleep(_ duration: Duration) async throws {
        sleeps.append(duration)
        try Task.checkCancellation()
        if autoAdvance {
            now += duration
            return
        }
        let id = UUID()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                if Task.isCancelled {
                    continuation.resume(throwing: CancellationError())
                    return
                }
                waiters[id] = Waiter(deadline: now + duration, continuation: continuation)
                notifyObservers()
            }
        } onCancel: {
            Task { await self.cancelWaiter(id) }
        }
    }

    /// Moves time forward and releases every sleep whose deadline has been reached.
    func advance(by duration: Duration) {
        now += duration
        let due = waiters.filter { $0.value.deadline <= now }
        for (id, waiter) in due {
            waiters[id] = nil
            waiter.continuation.resume()
        }
    }

    /// Suspends until at least `count` sleeps are pending (registered and not yet released/cancelled).
    func waitForPendingSleeps(_ count: Int) async {
        if waiters.count >= count { return }
        let id = UUID()
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            observers[id] = Observer(count: count, continuation: continuation)
        }
    }

    private func cancelWaiter(_ id: UUID) {
        guard let waiter = waiters.removeValue(forKey: id) else { return }
        waiter.continuation.resume(throwing: CancellationError())
    }

    private func notifyObservers() {
        let ready = observers.filter { waiters.count >= $0.value.count }
        for (id, observer) in ready {
            observers[id] = nil
            observer.continuation.resume()
        }
    }
}
