import Foundation
@testable import Spotter

@MainActor
final class FakePlaybackRuntime: PlaybackRuntimeManaging {
    var onEvent: (@MainActor (PlaybackRuntimeEvent) -> Void)?
    var failure: (any Error)?
    private(set) var demands: [(keepsScreenAwake: Bool, needsAudio: Bool)] = []
    private(set) var clearCount = 0
    private(set) var observing = false

    func setDemand(keepsScreenAwake: Bool, needsAudio: Bool) async throws {
        demands.append((keepsScreenAwake, needsAudio))
        if let failure { throw failure }
    }
    func clearDemand() { clearCount += 1 }
    func startObserving() { observing = true }
    func stopObserving() { observing = false }
    func send(_ event: PlaybackRuntimeEvent) { onEvent?(event) }
}
