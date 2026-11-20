import AVFAudio
import Foundation
import Playback
import UIKit

/// Aggregate-demand owner of audio activation and `isIdleTimerDisabled`.
/// Audio operations run in one serialized chain; latest demand wins.
@MainActor
final class PlaybackRuntime: PlaybackRuntimeManaging {
    var onEvent: (@MainActor (PlaybackRuntimeEvent) -> Void)?

    private struct Demand: Equatable {
        var keepsScreenAwake = false
        var needsAudio = false
    }

    private let audio: any PlaybackAudioSessionManaging
    private let notificationCenter: NotificationCenter
    private let setIdleTimerDisabled: @MainActor (Bool) -> Void

    private var generation = 0
    private var applied = Demand()
    /// The most recently requested demand; differs from `applied` while a transition is pending.
    private var target = Demand()
    private var audioActive = false
    private var tail: Task<Void, Never>?
    private var observers: [any NSObjectProtocol] = []

    init(
        audio: any PlaybackAudioSessionManaging,
        notificationCenter: NotificationCenter = .default,
        setIdleTimerDisabled: @escaping @MainActor (Bool) -> Void
    ) {
        self.audio = audio
        self.notificationCenter = notificationCenter
        self.setIdleTimerDisabled = setIdleTimerDisabled
    }

    static func live() -> PlaybackRuntime {
        PlaybackRuntime(audio: PlaybackAudioSession()) { UIApplication.shared.isIdleTimerDisabled = $0 }
    }

    func setDemand(keepsScreenAwake: Bool, needsAudio: Bool) async throws {
        let wanted = Demand(keepsScreenAwake: keepsScreenAwake, needsAudio: needsAudio)
        guard wanted != applied || target != applied else { return }
        target = wanted
        generation += 1
        let mine = generation
        if !wanted.keepsScreenAwake { setIdleTimerDisabled(false) }

        if wanted.needsAudio {
            let ok = await enqueueActivation().value
            guard mine == generation else { throw CancellationError() }
            guard ok else {
                applied = Demand()
                target = Demand()
                setIdleTimerDisabled(false)
                throw PlaybackProblem.audioSession
            }
        } else {
            await enqueueDeactivation(ifGeneration: mine).value
            guard mine == generation else { throw CancellationError() }
        }
        applied = wanted
        setIdleTimerDisabled(wanted.keepsScreenAwake)
    }

    func clearDemand() {
        generation += 1
        applied = Demand()
        target = Demand()
        setIdleTimerDisabled(false)
        _ = enqueueDeactivation(ifGeneration: generation)
    }

    func startObserving() {
        guard observers.isEmpty else { return }
        observers.append(notificationCenter.addObserver(
            forName: AVAudioSession.interruptionNotification, object: nil, queue: .main
        ) { [weak self] note in
            let type = (note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt)
                .flatMap(AVAudioSession.InterruptionType.init(rawValue:))
            let options = (note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt) ?? 0
            let resume = AVAudioSession.InterruptionOptions(rawValue: options).contains(.shouldResume)
            MainActor.assumeIsolated {
                switch type {
                case .began: self?.onEvent?(.interruptionBegan)
                case .ended: self?.onEvent?(.interruptionEnded(shouldResume: resume))
                default: break
                }
            }
        })
        observers.append(notificationCenter.addObserver(
            forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main
        ) { [weak self] note in
            let reason = (note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt)
                .flatMap(AVAudioSession.RouteChangeReason.init(rawValue:))
            MainActor.assumeIsolated {
                if reason == .oldDeviceUnavailable { self?.onEvent?(.privateRouteLost) }
            }
        })
    }

    func stopObserving() {
        observers.forEach(notificationCenter.removeObserver)
        observers = []
    }

    // MARK: Serialized audio chain

    private func enqueueActivation() -> Task<Bool, Never> {
        let previous = tail
        let task = Task { () -> Bool in
            await previous?.value
            if self.audioActive { return true }
            do {
                try await self.audio.activate()
                self.audioActive = true
                return true
            } catch {
                return false
            }
        }
        tail = Task { _ = await task.value }
        return task
    }

    /// Deactivates only if no newer demand arrived since `generation` was taken.
    private func enqueueDeactivation(ifGeneration expected: Int) -> Task<Void, Never> {
        let previous = tail
        let task = Task {
            await previous?.value
            guard self.generation == expected, self.audioActive else { return }
            await self.audio.deactivate()
            self.audioActive = false
        }
        tail = task
        return task
    }
}
