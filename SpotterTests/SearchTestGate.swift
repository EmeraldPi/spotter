import Foundation

/// A cancellation-aware continuation gate for deterministic tests: `wait()` suspends until `open()` and throws
/// `CancellationError` when its task is cancelled. Counts entries; never sleeps.
actor SearchTestGate {
    private var waiters: [UUID: CheckedContinuation<Void, any Error>] = [:]
    private var entryWaiters: [(count: Int, continuation: CheckedContinuation<Void, Never>)] = []
    private var isOpen: Bool
    private(set) var entered = 0
    private(set) var cancelled = 0

    init(open: Bool = false) { isOpen = open }

    func wait() async throws {
        entered += 1
        let ready = entryWaiters.filter { entered >= $0.count }
        entryWaiters.removeAll { entered >= $0.count }
        for waiter in ready { waiter.continuation.resume() }
        if isOpen { return }
        let id = UUID()
        do {
            try await suspend(id)
        } catch {
            cancelled += 1
            throw error
        }
    }

    private func suspend(_ id: UUID) async throws {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                if Task.isCancelled {
                    continuation.resume(throwing: CancellationError())
                } else {
                    self.waiters[id] = continuation
                }
            }
        } onCancel: {
            Task { await self.cancelWaiter(id) }
        }
    }

    func open() {
        isOpen = true
        let all = waiters
        waiters = [:]
        for continuation in all.values { continuation.resume() }
    }

    func close() { isOpen = false }

    /// Suspends until at least `count` callers have entered `wait()`.
    func untilEntered(_ count: Int = 1) async {
        if entered >= count { return }
        await withCheckedContinuation { entryWaiters.append((count, $0)) }
    }

    private func cancelWaiter(_ id: UUID) {
        waiters.removeValue(forKey: id)?.resume(throwing: CancellationError())
    }
}

/// A `Sendable` counter for injected closures.
actor SearchTestCounter {
    private(set) var value = 0
    private(set) var items: [String] = []
    func bump(_ item: String = "") { value += 1; items.append(item) }
}
