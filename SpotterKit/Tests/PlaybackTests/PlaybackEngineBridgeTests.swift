import Foundation
import Testing
@testable import Playback

@MainActor
struct PlaybackEngineBridgeTests {
    private final class Sink {
        var received: [(UUID, PlaybackEngineEvent)] = []
    }

    private func makeBridge() -> (PlaybackEngineBridge, Sink) {
        let sink = Sink()
        let bridge = PlaybackEngineBridge { id, event in sink.received.append((id, event)) }
        return (bridge, sink)
    }

    @Test func currentEpochEventsCarryTheirAttempt() {
        let (bridge, sink) = makeBridge()
        let attempt = UUID()
        let epoch = bridge.begin(attemptID: attempt)
        bridge.handle(engineEvent: .status(.playing), epoch: epoch)
        #expect(sink.received.count == 1)
        #expect(sink.received[0].0 == attempt)
    }

    @Test func oldEpochEventsNeverReachASuccessor() {
        let (bridge, sink) = makeBridge()
        let first = bridge.begin(attemptID: UUID())
        let secondAttempt = UUID()
        let second = bridge.begin(attemptID: secondAttempt)
        #expect(second != first)
        bridge.handle(engineEvent: .failed(.refused), epoch: first)
        bridge.handle(engineEvent: .status(.ended), epoch: first)
        bridge.handle(engineEvent: .liveSourceReset, epoch: first)
        #expect(sink.received.isEmpty)
        bridge.handle(engineEvent: .status(.playing), epoch: second)
        #expect(sink.received.count == 1)
        #expect(sink.received[0].0 == secondAttempt)
    }

    @Test func invalidateDropsEverythingUntilTheNextBegin() {
        let (bridge, sink) = makeBridge()
        let epoch = bridge.begin(attemptID: UUID())
        bridge.invalidate()
        bridge.handle(engineEvent: .status(.playing), epoch: epoch)
        bridge.handle(engineEvent: .failed(.unsupported), epoch: epoch)
        #expect(sink.received.isEmpty)
        let next = bridge.begin(attemptID: UUID())
        #expect(next > epoch)
    }

    @Test func epochsAreStrictlyIncreasing() {
        let (bridge, _) = makeBridge()
        let a = bridge.begin(attemptID: UUID())
        bridge.invalidate()
        let b = bridge.begin(attemptID: UUID())
        #expect(b > a)
    }
}
