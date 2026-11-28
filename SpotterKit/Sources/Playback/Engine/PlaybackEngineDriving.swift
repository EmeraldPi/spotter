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

    // MARK: Player essentials (no-op defaults below, so existing conformers compile unchanged)

    /// Records the policy and identity the next load configures the engine with. Called before every load.
    func applySessionPolicy(_ policy: PlaybackSessionPolicy, identity: PlaybackNowPlayingIdentity)
    /// What a Picture in Picture controller can be built around, nil while there is none.
    var pictureSource: PlaybackPictureSource? { get }
    func setPictureInPictureActive(_ active: Bool)
    /// True after the background policy released the video item.
    var needsForegroundVideoRestore: Bool { get }
    func claimNowPlaying()
    /// nil clears the subtitle.
    func selectSubtitleTrack(id: Int?)
    func selectAudioTrack(id: Int)
    func setNativeSubtitleRendering(_ enabled: Bool)
    func setAirPlayReceiverShowsVideo(_ shows: Bool)
    func setScreenMirrored(_ mirrored: Bool)
    func setVideoGravity(_ gravity: PlaybackVideoGravity)
    func currentSubtitleFrame() -> PlaybackSubtitleFrame
}

extension PlaybackEngineDriving {
    public func applySessionPolicy(_ policy: PlaybackSessionPolicy, identity: PlaybackNowPlayingIdentity) {}
    public var pictureSource: PlaybackPictureSource? { nil }
    public func setPictureInPictureActive(_ active: Bool) {}
    public var needsForegroundVideoRestore: Bool { false }
    public func claimNowPlaying() {}
    public func selectSubtitleTrack(id: Int?) {}
    public func selectAudioTrack(id: Int) {}
    public func setNativeSubtitleRendering(_ enabled: Bool) {}
    public func setAirPlayReceiverShowsVideo(_ shows: Bool) {}
    public func setScreenMirrored(_ mirrored: Bool) {}
    public func setVideoGravity(_ gravity: PlaybackVideoGravity) {}
    public func currentSubtitleFrame() -> PlaybackSubtitleFrame { .empty }
}
