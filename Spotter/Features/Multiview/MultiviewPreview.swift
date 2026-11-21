#if DEBUG
import SwiftUI

/// A Multiview over fake engines. `visibleLimit` 4 stands in for an expanded viewport (iPad or phone landscape).
struct MultiviewPreview: View {
    @State private var coordinator: PlaybackCoordinator
    private let scenario: MultiviewDemoScenario?

    init(scenario: MultiviewDemoScenario?, visibleLimit: Int) {
        self.scenario = scenario
        let coordinator = PlaybackCoordinator.preview()
        coordinator.applyContext(selectedTab: .multiview, scenePhase: .active, visibleLimit: visibleLimit)
        if let scenario { coordinator.seedMultiviewDemo(scenario) }
        _coordinator = State(initialValue: coordinator)
    }

    var body: some View {
        MultiviewView()
            .environment(coordinator)
            .environment(PreviewData.scheduleStore())
            .environment(PreviewData.matchStore())
            .preferredColorScheme(.dark)
            .task { if let scenario { await coordinator.presentMultiviewDemoInteraction(scenario) } }
    }
}

#Preview("Multiview – empty") { MultiviewPreview(scenario: nil, visibleLimit: 2) }
#Preview("Multiview – portrait two") { MultiviewPreview(scenario: .four, visibleLimit: 2) }
#Preview("Multiview – expanded grid") { MultiviewPreview(scenario: .four, visibleLimit: 4) }
#Preview("Multiview – expanded focus") { MultiviewPreview(scenario: .focus, visibleLimit: 4) }
#Preview("Multiview – swap picker") { MultiviewPreview(scenario: .swap, visibleLimit: 2) }
#Preview("Multiview – connection limit, large text") {
    MultiviewPreview(scenario: .connectionLimit, visibleLimit: 4).dynamicTypeSize(.accessibility3)
}
#endif
