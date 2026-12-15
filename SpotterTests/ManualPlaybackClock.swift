import Foundation
import Playback

/// A deterministic clock for app-side tests that need recovery timing. Sleeps complete only when `advance(by:)`
/// moves time past their deadline; a cancelled sleep throws and is removed. No wall-clock time is used.
@MainActor
final class ManualPlaybackClock {
    private struct Waiter {
        let id: Int
        let deadline: Duration
        let continuation: CheckedContinuation<Void, any Error>
    }

    private(set) var now: Duration = .zero
    private var waiters: [Waiter] = []
    private var cancelledEarly: Set<Int> = []
    private var nextID = 0

    var pendingSleeps: Int { waiters.count }

    private var sleepObservers: [CheckedContinuation<Void, Never>] = []

    func waitForSleep() async {
        guard waiters.isEmpty else { return }
        await withCheckedContinuation { sleepObservers.append($0) }
    }

    var timing: PlaybackTiming {
        PlaybackTiming(now: { [self] in now }, sleep: { [self] duration in try await sleep(duration) })
    }

    func sleep(_ duration: Duration) async throws {
        try Task.checkCancellation()
        nextID += 1
        let id = nextID
        let deadline = now + duration
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                if cancelledEarly.remove(id) != nil {
                    continuation.resume(throwing: CancellationError())
                } else {
                    waiters.append(Waiter(id: id, deadline: deadline, continuation: continuation))
                    for observer in sleepObservers { observer.resume() }
                    sleepObservers.removeAll()
                }
            }
        } onCancel: {
            Task { @MainActor in self.cancel(id) }
        }
    }

    private func cancel(_ id: Int) {
        if let index = waiters.firstIndex(where: { $0.id == id }) {
            waiters.remove(at: index).continuation.resume(throwing: CancellationError())
        } else {
            cancelledEarly.insert(id)
        }
    }

    func advance(by seconds: Int) async {
        let target = now + .seconds(seconds)
        await settle()
        while let next = waiters.filter({ $0.deadline <= target }).min(by: { $0.deadline < $1.deadline }) {
            now = max(now, next.deadline)
            waiters.removeAll { $0.id == next.id }
            next.continuation.resume()
            await settle()
        }
        now = target
        await settle()
    }
}
