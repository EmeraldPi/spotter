import Foundation
#if os(tvOS)
@testable import SpotterTV
#else
@testable import Spotter
#endif

@MainActor
final class FakePlaybackRuntime: PlaybackRuntimeManaging {
    var onEvent: (@MainActor (PlaybackRuntimeEvent) -> Void)?
    var failure: (any Error)?
    private(set) var demands: [(keepsScreenAwake: Bool, needsAudio: Bool)] = []
    private(set) var clearCount = 0
    private(set) var observing = false
    /// Ordered record of "demand" / "clear" calls, for gap assertions.
    private(set) var calls: [String] = []
    /// Optional shared trace so ordering against engines can be asserted.
    var trace: (@MainActor (String) -> Void)?

    private var gated = false
    private var generation = 0
    private var waiters: [CheckedContinuation<Void, Never>] = []

    /// While gated, `setDemand` suspends until `openGate()`; like the real runtime, a `clearDemand()` (or newer
    /// demand) that happened meanwhile makes it throw `CancellationError`.
    func gateActivation() { gated = true }
    func openGate() {
        gated = false
        let pending = waiters
        waiters = []
        pending.forEach { $0.resume() }
    }

    func setDemand(keepsScreenAwake: Bool, needsAudio: Bool) async throws {
        demands.append((keepsScreenAwake, needsAudio))
        calls.append("demand")
        trace?("runtime:demand")
        generation += 1
        let mine = generation
        if gated { await withCheckedContinuation { waiters.append($0) } }
        guard mine == generation else { throw CancellationError() }
        if let failure { throw failure }
    }

    func clearDemand() {
        clearCount += 1
        generation += 1
        calls.append("clear")
        trace?("runtime:clear")
    }

    func startObserving() { observing = true }
    func stopObserving() { observing = false }
    func send(_ event: PlaybackRuntimeEvent) { onEvent?(event) }
}
