/// A one-shot signal for coordinating engine tests without timing: `wait()` suspends until `fire()` ran
/// (returns at once if it already did). No polling, no yields, no sleeps.
@MainActor
final class SyncTestSignal {
    private var fired = false
    private var waiting: [CheckedContinuation<Void, Never>] = []

    var hasFired: Bool { fired }

    func fire() {
        guard !fired else { return }
        fired = true
        let resumed = waiting
        waiting = []
        for continuation in resumed { continuation.resume() }
    }

    func wait() async {
        if fired { return }
        await withCheckedContinuation { waiting.append($0) }
    }
}
