/// Owns audio-session activation and the screen-awake flag on behalf of playback.
@MainActor
protocol PlaybackRuntimeManaging: AnyObject {
    var onEvent: (@MainActor (PlaybackRuntimeEvent) -> Void)? { get set }

    /// Latest demand wins. Returns once audio is active (when needed) and the idle flag matches.
    /// Throws `PlaybackProblem.audioSession` on activation failure and `CancellationError` when a
    /// newer demand or `clearDemand()` superseded this call (callers must not start engines then).
    func setDemand(keepsScreenAwake: Bool, needsAudio: Bool) async throws

    /// Synchronously invalidates every in-flight demand and turns the idle flag off; serialized
    /// deactivation is scheduled, never awaited.
    func clearDemand()

    func startObserving()
    func stopObserving()
}
