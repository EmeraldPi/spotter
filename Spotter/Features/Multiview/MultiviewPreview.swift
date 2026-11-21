#if DEBUG
import SwiftUI

/// A Multiview over fake engines. `visibleLimit` 4 stands in for an expanded viewport (iPad or phone landscape).
struct MultiviewPreview: View {
    @State private var coordinator: PlaybackCoordinator
    private let scenario: MultiviewDemoScenario?
    private let appearance: ColorScheme

    /// `appearance` is the root scheme: under `.light` the empty state inherits light chrome while active video
    /// tiles keep their scoped dark chrome.
    init(scenario: MultiviewDemoScenario?, visibleLimit: Int, appearance: ColorScheme = .dark) {
        self.scenario = scenario
        self.appearance = appearance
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
            .preferredColorScheme(appearance)
            .task { if let scenario { await coordinator.presentMultiviewDemoInteraction(scenario) } }
    }
}

#Preview("Multiview – empty") { MultiviewPreview(scenario: nil, visibleLimit: 2) }
#Preview("Multiview – empty, light") { MultiviewPreview(scenario: nil, visibleLimit: 2, appearance: .light) }
#Preview("Multiview – portrait two") { MultiviewPreview(scenario: .four, visibleLimit: 2) }
#Preview("Multiview – portrait two, light") {
    MultiviewPreview(scenario: .four, visibleLimit: 2, appearance: .light)
}
#Preview("Multiview – expanded grid, light") {
    MultiviewPreview(scenario: .four, visibleLimit: 4, appearance: .light)
}
#Preview("Multiview – expanded grid") { MultiviewPreview(scenario: .four, visibleLimit: 4) }
#Preview("Multiview – expanded focus") { MultiviewPreview(scenario: .focus, visibleLimit: 4) }
#Preview("Multiview – swap picker") { MultiviewPreview(scenario: .swap, visibleLimit: 2) }
#Preview("Multiview – connection limit, large text") {
    MultiviewPreview(scenario: .connectionLimit, visibleLimit: 4).dynamicTypeSize(.accessibility3)
}
#endif
