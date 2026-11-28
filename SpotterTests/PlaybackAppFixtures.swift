import Foundation
import Playback
import SpotterModels
import SwiftUI
#if os(tvOS)
@testable import SpotterTV
#else
@testable import Spotter
#endif

@MainActor
func settle(_ rounds: Int = 40) async {
    for _ in 0..<rounds { await Task.yield() }
}

enum PlaybackAppFixtures {
    static let sourceA = SourceID(rawValue: UUID(uuidString: "00000000-0000-0000-0000-0000000000A1")!)
    static let sourceB = SourceID(rawValue: UUID(uuidString: "00000000-0000-0000-0000-0000000000B2")!)

    static func channel(_ key: String, source: SourceID = sourceA, url: String? = nil) -> Channel {
        Channel(
            id: ChannelID(sourceID: source, key: key), sourceID: source, name: key, normalizedName: key.lowercased(),
            streamURL: URL(string: url ?? "https://\(key).example.invalid/stream")!)
    }

    static func id(_ key: String, source: SourceID = sourceA) -> ChannelID { ChannelID(sourceID: source, key: key) }

    static func request(_ keys: String..., source: SourceID = sourceA) -> PlaybackRequest {
        let candidates = keys.map { PlaybackCandidate(channel: channel($0, source: source), sourceName: "Source") }
        let queue = PlaybackQueue(candidates: candidates, selected: id(keys[0], source: source))!
        return PlaybackRequest(game: nil, kind: .name, queue: queue)
    }

    static func lookup(_ keys: [String], source: SourceID = sourceA) -> [ChannelID: Channel] {
        Dictionary(uniqueKeysWithValues: keys.map { (id($0, source: source), channel($0, source: source)) })
    }
}

/// A coordinator wired to fakes, with one shared trace across the runtime and every engine.
@MainActor
final class PlaybackEnv {
    let runtime = FakePlaybackRuntime()
    let hub = FakeEngineHub()
    let coordinator: PlaybackCoordinator

    init(
        requiresValidation: Bool = false, singlePolicy: PlaybackSessionPolicy = .standard,
        clock: ManualPlaybackClock? = nil
    ) {
        let hub = hub
        let timing = clock?.timing ?? .live
        let factory: @MainActor (PlaybackRequest) -> PlaybackController = {
            PlaybackController(request: $0, engineFactory: hub.make, timing: timing)
        }
        coordinator = PlaybackCoordinator(
            runtime: runtime, multiview: MultiviewSession(controllerFactory: factory), controllerFactory: factory,
            requiresValidation: requiresValidation, singlePolicy: singlePolicy)
        runtime.trace = { hub.record($0) }
    }

    func context(
        _ tab: AppTab = .games, _ phase: ScenePhase = .active, limit: Int = MultiviewSession.compactLimit
    ) {
        // Like the root: open the requested Multiview tab, acknowledge, then apply the real context.
        if let id = coordinator.multiviewNavigationID { coordinator.acknowledgeMultiviewNavigation(id: id) }
        coordinator.applyContext(selectedTab: tab, scenePhase: phase, visibleLimit: limit)
    }

    /// Foreground on Games, sources enabled, ready for playback.
    func ready() {
        coordinator.restrictSources(to: [PlaybackAppFixtures.sourceA, PlaybackAppFixtures.sourceB])
        context()
    }
}
