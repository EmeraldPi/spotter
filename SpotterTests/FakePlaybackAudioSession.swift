import Foundation
@testable import Spotter

/// Records calls; optionally suspends activation until `openGate()` and can be told to fail.
actor FakePlaybackAudioSession: PlaybackAudioSessionManaging {
    struct Failure: Error {}

    private(set) var activateCalls = 0
    private(set) var deactivateCalls = 0
    private(set) var activeNow = false
    private var gated = false
    private var shouldFail = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func gateActivation() { gated = true }
    func failActivation() { shouldFail = true }
    func openGate() {
        gated = false
        waiters.forEach { $0.resume() }
        waiters = []
    }

    func activate() async throws {
        activateCalls += 1
        if gated { await withCheckedContinuation { waiters.append($0) } }
        if shouldFail { throw Failure() }
        activeNow = true
    }

    func deactivate() async {
        deactivateCalls += 1
        activeNow = false
    }
}
