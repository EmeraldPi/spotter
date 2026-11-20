import Playback
import SwiftUI

/// The full-screen player: black aspect-fit video, status overlay and always-visible controls. Closing and
/// Add-to-Multiview are coordinator actions keyed by this controller's ID, so a stale view can never affect a newer
/// player; there is no blind `onDisappear` stop.
struct PlayerView: View {
    let controller: PlaybackController
    @Environment(PlaybackCoordinator.self) private var coordinator

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            PlaybackSurface(controller: controller)
                .ignoresSafeArea()
            PlayerStatusOverlay(controller: controller)
            PlayerControls(
                controller: controller,
                onClose: { coordinator.closeSingle(id: controller.id) },
                onAdd: {
                    let id = controller.id
                    let request = controller.request
                    Task { await coordinator.addToMultiview(request, fromSingleID: id) }
                })
        }
        .preferredColorScheme(.dark)
        .statusBarHidden()
    }
}

#if DEBUG
#Preview("Player – playing") { PlayerPreview(scenario: .single) }
#Preview("Player – reconnecting") { PlayerPreview(scenario: .reconnecting) }
#Preview("Player – error") { PlayerPreview(scenario: .error) }
#Preview("Player – large text") { PlayerPreview(scenario: .connectionLimit).dynamicTypeSize(.accessibility3) }

private struct PlayerPreview: View {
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
