import AVFAudio
import Foundation
import Playback
import Testing
@testable import Spotter

@MainActor
@Suite struct PlaybackRuntimeTests {
    final class Idle { var values: [Bool] = []; var current: Bool { values.last ?? false } }

    func make(_ audio: FakePlaybackAudioSession, _ center: NotificationCenter = NotificationCenter())
        -> (PlaybackRuntime, Idle)
    {
        let idle = Idle()
        let runtime = PlaybackRuntime(audio: audio, notificationCenter: center) { idle.values.append($0) }
        return (runtime, idle)
    }

    func spin(until condition: () async -> Bool) async {
        for _ in 0..<500 where !(await condition()) { await Task.yield() }
    }

    @Test func noDemandMakesNoAudioCall() async throws {
        let audio = FakePlaybackAudioSession()
        let (runtime, idle) = make(audio)
        try await runtime.setDemand(keepsScreenAwake: false, needsAudio: false)
        #expect(await audio.activateCalls == 0)
        #expect(await audio.deactivateCalls == 0)
        #expect(idle.values.isEmpty)
    }

    @Test func positiveDemandActivatesAndDisablesIdle() async throws {
        let audio = FakePlaybackAudioSession()
        let (runtime, idle) = make(audio)
        try await runtime.setDemand(keepsScreenAwake: true, needsAudio: true)
        #expect(await audio.activeNow)
        #expect(idle.current)
    }

    @Test func sameDemandIsNoOp() async throws {
        let audio = FakePlaybackAudioSession()
        let (runtime, idle) = make(audio)
        try await runtime.setDemand(keepsScreenAwake: true, needsAudio: true)
        let writes = idle.values.count
        try await runtime.setDemand(keepsScreenAwake: true, needsAudio: true)
        #expect(await audio.activateCalls == 1)
        #expect(idle.values.count == writes)
    }

    @Test func pauseClearsAwakeButKeepsAudio() async throws {
        let audio = FakePlaybackAudioSession()
        let (runtime, idle) = make(audio)
        try await runtime.setDemand(keepsScreenAwake: true, needsAudio: true)
        try await runtime.setDemand(keepsScreenAwake: false, needsAudio: true)
        #expect(!idle.current)
        #expect(await audio.deactivateCalls == 0)
    }

    @Test func lastRemovalDeactivatesOnce() async throws {
        let audio = FakePlaybackAudioSession()
        let (runtime, idle) = make(audio)
        try await runtime.setDemand(keepsScreenAwake: true, needsAudio: true)
        try await runtime.setDemand(keepsScreenAwake: false, needsAudio: false)
        try await runtime.setDemand(keepsScreenAwake: false, needsAudio: false)
        #expect(!idle.current)
        #expect(await audio.deactivateCalls == 1)
        #expect(await !audio.activeNow)
    }

    @Test func failedActivationMapsToAudioSessionProblem() async {
        let audio = FakePlaybackAudioSession()
        await audio.failActivation()
        let (runtime, idle) = make(audio)
        await #expect(throws: PlaybackProblem.audioSession) {
            try await runtime.setDemand(keepsScreenAwake: true, needsAudio: true)
        }
        #expect(!idle.current)
    }

    @Test func clearDuringActivationTurnsIdleOffBeforeGateOpensAndDeactivatesLate() async throws {
        let audio = FakePlaybackAudioSession()
        await audio.gateActivation()
        let (runtime, idle) = make(audio)
        let pending = Task { try await runtime.setDemand(keepsScreenAwake: true, needsAudio: true) }
        await spin { await audio.activateCalls == 1 }
        runtime.clearDemand()
        #expect(!idle.current)
        await audio.openGate()
        await #expect(throws: CancellationError.self) { try await pending.value }
        await spin { await audio.deactivateCalls == 1 }
        #expect(await audio.deactivateCalls == 1)
        #expect(await !audio.activeNow)
        #expect(!idle.current)
    }

    @Test func olderClearDoesNotDeactivateNewerDemand() async throws {
        let audio = FakePlaybackAudioSession()
        await audio.gateActivation()
        let (runtime, idle) = make(audio)
        let first = Task { try await runtime.setDemand(keepsScreenAwake: true, needsAudio: true) }
        await spin { await audio.activateCalls == 1 }
        runtime.clearDemand()
        let second = Task { try await runtime.setDemand(keepsScreenAwake: true, needsAudio: true) }
        await Task.yield()
        await audio.openGate()
        _ = try? await first.value
        try await second.value
        #expect(await audio.deactivateCalls == 0)
        #expect(await audio.activeNow)
        #expect(idle.current)
    }

    @Test func newerDemandMatchingAppliedInvalidatesGatedActivation() async throws {
        let audio = FakePlaybackAudioSession()
        await audio.gateActivation()
        let (runtime, idle) = make(audio)
        let older = Task { try await runtime.setDemand(keepsScreenAwake: true, needsAudio: true) }
        await spin { await audio.activateCalls == 1 }
        let newer = Task { try await runtime.setDemand(keepsScreenAwake: false, needsAudio: false) }
        await Task.yield()
        await audio.openGate()
        await #expect(throws: CancellationError.self) { try await older.value }
        try await newer.value
        #expect(await !audio.activeNow)
        #expect(await audio.deactivateCalls == 1)
        #expect(!idle.current)
    }

    @Test func airPlayRouteGainIsClaimedOnlyFromNothing() {
        #expect(PlaybackRuntime.airPlayRouteGained(previous: nil, current: ["a"]))
        #expect(PlaybackRuntime.airPlayRouteGained(previous: [], current: ["a"]))
        #expect(!PlaybackRuntime.airPlayRouteGained(previous: ["a"], current: ["a"]))
        #expect(!PlaybackRuntime.airPlayRouteGained(previous: ["a"], current: []))
        #expect(!PlaybackRuntime.airPlayRouteGained(previous: ["a"], current: ["b"]))
        #expect(!PlaybackRuntime.airPlayRouteGained(previous: [], current: []))
        #expect(!PlaybackRuntime.airPlayRouteGained(previous: nil, current: []))
    }

    @Test func routeChangeFromNothingToAReceiverEmitsAGain() async {
        let center = NotificationCenter()
        var outputs: Set<String> = []
        let runtime = PlaybackRuntime(audio: FakePlaybackAudioSession(), notificationCenter: center, airPlayOutputs: { outputs }) { _ in }
        var events: [PlaybackRuntimeEvent] = []
        runtime.onEvent = { events.append($0) }
        runtime.startObserving()
        #expect(events.isEmpty)  // the baseline snapshot never counts as a gain
        outputs = ["tv"]
        center.post(name: AVAudioSession.routeChangeNotification, object: nil, userInfo: [
            AVAudioSessionRouteChangeReasonKey: AVAudioSession.RouteChangeReason.categoryChange.rawValue])
        await spin { events.count >= 1 }
        #expect(events == [.airPlayRouteGained])
    }

    @Test func receiverChangeIsClaimedOnlyWhenAirPlayOutputsDiffer() {
        #expect(!PlaybackRuntime.airPlayReceiverChanged(previous: nil, current: ["a"]))
        #expect(!PlaybackRuntime.airPlayReceiverChanged(previous: [], current: ["a"]))
        #expect(!PlaybackRuntime.airPlayReceiverChanged(previous: ["a"], current: ["a"]))
        #expect(PlaybackRuntime.airPlayReceiverChanged(previous: ["a"], current: []))
        #expect(PlaybackRuntime.airPlayReceiverChanged(previous: ["a"], current: ["b"]))
    }

    @Test func routeLossWithTheSameReceiverOnlyPauses() async {
        let center = NotificationCenter()
        let runtime = PlaybackRuntime(audio: FakePlaybackAudioSession(), notificationCenter: center, airPlayOutputs: { ["tv"] }) { _ in }
        var events: [PlaybackRuntimeEvent] = []
        runtime.onEvent = { events.append($0) }
        runtime.startObserving()
        center.post(name: AVAudioSession.routeChangeNotification, object: nil, userInfo: [
            AVAudioSessionRouteChangeReasonKey: AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue])
        await spin { events.count >= 1 }
        #expect(events == [.privateRouteLost])
    }

    @Test func routeLossThatDropsTheReceiverClaimsAChangeThenPauses() async {
        let center = NotificationCenter()
        var outputs: Set<String> = ["tv"]
        let runtime = PlaybackRuntime(audio: FakePlaybackAudioSession(), notificationCenter: center, airPlayOutputs: { outputs }) { _ in }
        var events: [PlaybackRuntimeEvent] = []
        runtime.onEvent = { events.append($0) }
        runtime.startObserving()
        outputs = []
        center.post(name: AVAudioSession.routeChangeNotification, object: nil, userInfo: [
            AVAudioSessionRouteChangeReasonKey: AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue])
        await spin { events.count >= 2 }
        #expect(events == [.airPlayReceiverChanged, .privateRouteLost])
    }

    @Test func interruptionAndRouteNotificationsBecomeEvents() async {
        let center = NotificationCenter()
        let (runtime, _) = make(FakePlaybackAudioSession(), center)
        var events: [PlaybackRuntimeEvent] = []
        runtime.onEvent = { events.append($0) }
        runtime.startObserving()
        runtime.startObserving()
        center.post(name: AVAudioSession.interruptionNotification, object: nil, userInfo: [
            AVAudioSessionInterruptionTypeKey: AVAudioSession.InterruptionType.began.rawValue])
        center.post(name: AVAudioSession.interruptionNotification, object: nil, userInfo: [
            AVAudioSessionInterruptionTypeKey: AVAudioSession.InterruptionType.ended.rawValue,
            AVAudioSessionInterruptionOptionKey: AVAudioSession.InterruptionOptions.shouldResume.rawValue])
        center.post(name: AVAudioSession.routeChangeNotification, object: nil, userInfo: [
            AVAudioSessionRouteChangeReasonKey: AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue])
        await spin { events.count >= 3 }
        #expect(events == [.interruptionBegan, .interruptionEnded(shouldResume: true), .privateRouteLost])

        runtime.stopObserving()
        center.post(name: AVAudioSession.interruptionNotification, object: nil, userInfo: [
            AVAudioSessionInterruptionTypeKey: AVAudioSession.InterruptionType.began.rawValue])
        try? await Task.sleep(for: .milliseconds(50))
        #expect(events.count == 3)
    }
}
