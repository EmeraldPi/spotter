import Foundation
@testable import Playback

/// A scriptable engine driver that records lifetime, load and event ordering. It never touches AetherEngine.
@MainActor
final class FakePlaybackEngine: PlaybackEngineDriving {
    enum LoadBehavior {
        case immediate
        /// Waits (cooperatively, cancellation-aware) until `releaseGate()` is called.
        case gated
        case failing(any Error)
    }

    /// Ordered log of everything the controller did to this fake: "onEvent=set", "volume=0.0", "load-enter", "stop"...
    private(set) var log: [String] = []
    private(set) var loadCount = 0
    private(set) var stopCount = 0
    private(set) var playCount = 0
    private(set) var pauseCount = 0
    private(set) var loadedCandidates: [ChannelIDKey] = []
    private(set) var lastRole: PlaybackOutputRole?
    private(set) var lastAutoplay: Bool?
    private(set) var lastAttemptID: UUID?
    private(set) var handlerInstalledOnLoadEntry = false
    var behavior: LoadBehavior = .immediate
    /// Optional shared trace (multiview tests) so ordering across engines can be asserted.
    var name = ""
    var trace: (@MainActor (String) -> Void)?
    var retryResult = false
    private var gateOpen = false

    typealias ChannelIDKey = String

    var onEvent: (@MainActor (UUID, PlaybackEngineEvent) -> Void)? {
        didSet { log.append(onEvent == nil ? "onEvent=nil" : "onEvent=set") }
    }

    var volume: Float = 1 {
        didSet { log.append("volume=\(volume)"); trace?("\(name):vol=\(volume)") }
    }

    func load(_ candidate: PlaybackCandidate, role: PlaybackOutputRole, autoplay: Bool, attemptID: UUID) async throws {
        // Mirrors the adapter contract: a load cancelled before it starts does nothing.
        try Task.checkCancellation()
        handlerInstalledOnLoadEntry = onEvent != nil
        log.append("load-enter")
        loadCount += 1
        trace?("\(name):load=\(role)")
        loadedCandidates.append(candidate.channel.id.rawValue)
        lastRole = role
        lastAutoplay = autoplay
        lastAttemptID = attemptID
        switch behavior {
        case .immediate:
            break
        case .gated:
            while !gateOpen {
                try Task.checkCancellation()
                await Task.yield()
            }
            try Task.checkCancellation()
        case .failing(let error):
            throw error
        }
        log.append("load-exit")
    }

    func releaseGate() { gateOpen = true }

    func retryLiveSourceRecovery() -> Bool {
        log.append("retry")
        return retryResult
    }

    func play() { playCount += 1; log.append("play") }
    func pause() { pauseCount += 1; log.append("pause") }
    func stop() { stopCount += 1; log.append("stop"); trace?("\(name):stop") }

    // Media seam commands: each is logged so ordering against load can be asserted.
    var needsForegroundVideoRestore = false
    /// Mirrors the adapter: a `.standard` engine never exposes a picture source.
    var pictureSource: PlaybackPictureSource? {
        get { appliedPolicy == .pictureInPicture ? storedPictureSource : nil }
        set { storedPictureSource = newValue }
    }
    private var storedPictureSource: PlaybackPictureSource?
    private(set) var appliedPolicy = PlaybackSessionPolicy.standard
    var subtitleFrame = PlaybackSubtitleFrame.empty

    func applySessionPolicy(_ policy: PlaybackSessionPolicy, identity: PlaybackNowPlayingIdentity) {
        appliedPolicy = policy
        log.append("policy=\(policy == .standard ? "standard" : "pictureInPicture")")
    }
    func setPictureInPictureActive(_ active: Bool) { log.append("pip=\(active)") }
    func claimNowPlaying() { log.append("claim") }
    func selectSubtitleTrack(id: Int?) { log.append("subtitle=\(id.map(String.init) ?? "off")") }
    func selectAudioTrack(id: Int) { log.append("audio=\(id)") }
    func setNativeSubtitleRendering(_ enabled: Bool) { log.append("nativeRendering=\(enabled)") }
    func setAirPlayReceiverShowsVideo(_ shows: Bool) { log.append("receiverVideo=\(shows)") }
    func setScreenMirrored(_ mirrored: Bool) { log.append("mirrored=\(mirrored)") }
    func setVideoGravity(_ gravity: PlaybackVideoGravity) { log.append("gravity=\(gravity == .fit ? "fit" : "fill")") }
    func currentSubtitleFrame() -> PlaybackSubtitleFrame { subtitleFrame }

    /// Emits an event the way an adapter would, tagged with the attempt it belongs to.
    func emit(_ event: PlaybackEngineEvent, attempt: UUID? = nil) {
        guard let id = attempt ?? lastAttemptID else { return }
        onEvent?(id, event)
    }
}

/// Collects the fakes a controller creates and can fail creation.
@MainActor
final class FakeEngineFactory {
    var engines: [FakePlaybackEngine] = []
    private(set) var tags: [String] = []
    var failure: (any Error)?
    var behavior: FakePlaybackEngine.LoadBehavior = .immediate

    var make: @MainActor (String) throws -> any PlaybackEngineDriving {
        { [self] tag in
            if let failure { throw failure }
            let fake = FakePlaybackEngine()
            fake.behavior = behavior
            engines.append(fake)
            tags.append(tag)
            return fake
        }
    }
}

/// Lets cooperative tasks run without wall-clock sleeps.
@MainActor
func settle(_ rounds: Int = 30) async {
    for _ in 0..<rounds { await Task.yield() }
}
