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
            sleep: { try await clock.sleep($0) }, elapsed: { clock.now })
    }

    var liveState: GameState? { store.game(id: liveGame.id)?.status.state }

    /// Waits until an immediate first poll has finished and the loop is parked on its next deadline
    /// (`pendingSleeps == 1`). Bounded: if the loop never parks, the caller's expectation fails.
    func waitForParkedPollLoop() async {
        for _ in 0..<200 where clock.pendingSleeps == 0 {
            try? await Task.sleep(for: .milliseconds(5))
        }
    }
}
