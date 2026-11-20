import Foundation

/// The seam between a controller and one engine. The production adapter bridges AetherEngine; tests use fakes.
/// Events carry the ID of the attempt that was current **when they were emitted**.
@MainActor
public protocol PlaybackEngineDriving: AnyObject {
    var onEvent: (@MainActor (UUID, PlaybackEngineEvent) -> Void)? { get set }
    var volume: Float { get set }
    /// Loads `candidate`. Throws `CancellationError` when superseded or stopped, otherwise a `PlaybackProblem`.
    func load(_ candidate: PlaybackCandidate, role: PlaybackOutputRole, autoplay: Bool, attemptID: UUID) async throws
    /// Asks the engine to renew a live source in place. True means accepted, not recovered.
    func retryLiveSourceRecovery() -> Bool
    func play()
    func pause()
    func stop()
}
