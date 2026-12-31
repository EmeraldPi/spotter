#if DEBUG
import SwiftUI

/// A Multiview over fake engines.
struct MultiviewPreview: View {
    @State private var coordinator: PlaybackCoordinator
    private let scenario: MultiviewDemoScenario?
    private let appearance: ColorScheme

    /// `appearance` is the root scheme: under `.light` the empty state inherits light chrome while active video
    /// tiles keep their scoped dark chrome.
    init(scenario: MultiviewDemoScenario?, appearance: ColorScheme = .dark) {
        self.scenario = scenario
        self.appearance = appearance
        let coordinator = PlaybackCoordinator.preview()
        coordinator.applyContext(selectedTab: .multiview, scenePhase: .active, visibleLimit: 4)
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

#Preview("Multiview – empty") { MultiviewPreview(scenario: nil) }
#Preview("Multiview – empty, light") { MultiviewPreview(scenario: nil, appearance: .light) }
#Preview("Multiview – four") { MultiviewPreview(scenario: .four) }
#Preview("Multiview – four, light") {
    MultiviewPreview(scenario: .four, appearance: .light)
}
#Preview("Multiview – featured") { MultiviewPreview(scenario: .focus) }
#Preview("Multiview – swap picker") { MultiviewPreview(scenario: .swap) }
#Preview("Multiview – connection limit, large text") {
    MultiviewPreview(scenario: .connectionLimit).dynamicTypeSize(.accessibility3)
}
#endif
