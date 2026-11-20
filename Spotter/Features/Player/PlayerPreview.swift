#if DEBUG
import SwiftUI

struct PlayerPreview: View {
    let scenario: PlaybackDemoScenario
    @State private var coordinator: PlaybackCoordinator

    init(scenario: PlaybackDemoScenario) {
        self.scenario = scenario
        _coordinator = State(initialValue: PlaybackCoordinator.preview(scenario: scenario))
    }

    var body: some View {
        Group {
            if let controller = coordinator.singlePlayer { PlayerView(controller: controller).id(controller.id) }
            else { Color.black }
        }
        .environment(coordinator)
        .task { await coordinator.play(PlaybackPreviewData.request(scenario)) }
    }
}
#endif
