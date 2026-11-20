import Foundation
import Playback

/// Scriptable engine for coordinator tests. Conforms to the public seam only; it never touches AetherEngine.
@MainActor
final class FakePlaybackEngine: PlaybackEngineDriving {
    let name: String
    let trace: @MainActor (String) -> Void
    private(set) var loadCount = 0
    private(set) var stopCount = 0
    private(set) var lastRole: PlaybackOutputRole?
    private(set) var loadedChannel: String?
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
        loadedChannel = candidate.channel.id.rawValue
        trace("\(name):load=\(role)")
    }

    func retryLiveSourceRecovery() -> Bool { false }
    func play() {}
    func pause() {}
    func stop() {
        stopCount += 1
        trace("\(name):stop")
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
