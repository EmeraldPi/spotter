import Foundation
import Playback

/// Scriptable engine for coordinator tests. Conforms to the public seam only; it never touches AetherEngine.
@MainActor
final class FakePlaybackEngine: PlaybackEngineDriving {
    let name: String
    let trace: @MainActor (String) -> Void
    private(set) var loadCount = 0
    private(set) var stopCount = 0
    private(set) var playCount = 0
    private(set) var pauseCount = 0
    private(set) var claimCount = 0
    private(set) var retryCount = 0
    private(set) var receiverVideoCalls: [Bool] = []
    private(set) var lastRole: PlaybackOutputRole?
    private(set) var loadedChannel: String?
    private(set) var lastAttemptID: UUID?
    /// "policy=standard|pictureInPicture" per `applySessionPolicy`.
    private(set) var policies: [String] = []
    /// "pip=true|false" per `setPictureInPictureActive`.
    private(set) var pipLog: [String] = []
    /// Everything the player-essentials seam received, in order ("policy=…", "pip=…", "claim", "subtitle=…",
    /// "nativeRendering=…"), so a test can prove a tile engine never saw any of it.
    private(set) var seamCalls: [String] = []
    /// Whether `retryLiveSourceRecovery()` reports the request as accepted.
    var retryAccepts = false
    /// Scripts the engine's report that the background policy released the video item.
    var needsForegroundVideoRestore = false
    /// Scripts what a Picture in Picture controller could be built around.
    var pictureSource: PlaybackPictureSource?
    var onEvent: (@MainActor (UUID, PlaybackEngineEvent) -> Void)?
    var volume: Float = 1

    init(name: String, trace: @escaping @MainActor (String) -> Void) {
        self.name = name
        self.trace = trace
    }

    func load(_ candidate: PlaybackCandidate, role: PlaybackOutputRole, autoplay: Bool, attemptID: UUID) async throws {
        try Task.checkCancellation()
        loadCount += 1
        lastRole = role
        lastAttemptID = attemptID
        loadedChannel = candidate.channel.id.rawValue
        trace("\(name):load=\(role)")
    }

    func retryLiveSourceRecovery() -> Bool {
        retryCount += 1
        return retryAccepts
    }
    func play() {
        playCount += 1
        trace("\(name):play")
    }
    func pause() { pauseCount += 1 }
    func stop() {
        stopCount += 1
        trace("\(name):stop")
    }

    func applySessionPolicy(_ policy: PlaybackSessionPolicy, identity: PlaybackNowPlayingIdentity) {
        let entry = "policy=\(policy == .standard ? "standard" : "pictureInPicture")"
        policies.append(entry)
        seamCalls.append(entry)
    }

    func setAirPlayReceiverShowsVideo(_ shows: Bool) { receiverVideoCalls.append(shows) }

    func setPictureInPictureActive(_ active: Bool) {
        pipLog.append("pip=\(active)")
        seamCalls.append("pip=\(active)")
    }

    func claimNowPlaying() {
        claimCount += 1
        seamCalls.append("claim")
    }

    func selectSubtitleTrack(id: Int?) { seamCalls.append("subtitle=\(id.map(String.init) ?? "off")") }
    func setNativeSubtitleRendering(_ enabled: Bool) { seamCalls.append("nativeRendering=\(enabled)") }

    /// Emits an event the way the adapter would, tagged with the attempt that is current.
    func emit(_ event: PlaybackEngineEvent) {
        guard let lastAttemptID else { return }
        onEvent?(lastAttemptID, event)
    }
}

/// Creates fakes in order and keeps one shared ordered trace across engines (and the fake runtime).
@MainActor
final class FakeEngineHub {
    private(set) var engines: [FakePlaybackEngine] = []
    private(set) var log: [String] = []

    func record(_ entry: String) { log.append(entry) }

    var make: @MainActor (String) throws -> any PlaybackEngineDriving {
        { [self] _ in
            let engine = FakePlaybackEngine(name: "e\(engines.count + 1)") { [self] in log.append($0) }
            engines.append(engine)
            return engine
        }
    }

    /// Engines created and not yet stopped (a stop after another load for the same engine is not double counted).
    var liveCount: Int { engines.filter { $0.loadCount > 0 && $0.stopCount == 0 }.count }
}
