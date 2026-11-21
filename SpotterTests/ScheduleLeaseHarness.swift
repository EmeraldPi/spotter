import ESPNClient
import Foundation
import SpotterModels
@testable import Spotter

/// A real `ScheduleStore` (real fetch/merge) over a gated synthetic loader and a manual clock.
@MainActor
struct ScheduleLeaseHarness {
    let store: ScheduleStore
    let loader: GatedScheduleLoader
    let clock = ManualPlaybackClock()
    let liveGame = PreviewData.liveGame

    static func fixture(_ name: String) -> Data {
        let url = Bundle.main.url(forResource: name, withExtension: "json")!
        return try! Data(contentsOf: url)
    }

    init(payload: Data = ScheduleLeaseHarness.fixture("header-nba")) {
        let loader = GatedScheduleLoader(payload: payload)
        let clock = clock
        self.loader = loader
        store = ScheduleStore(
            previewGames: PreviewData.games, client: ESPNScheduleClient(loader: loader),
            sleep: { try await clock.sleep($0) })
    }

    var liveState: GameState? { store.game(id: liveGame.id)?.status.state }
}
