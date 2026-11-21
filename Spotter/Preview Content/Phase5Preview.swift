#if DEBUG
import SwiftUI

/// Isolated Phase 5 preview host: fresh fixture stores and the same seed/route functions the app's demo startup
/// uses. Never touches real storage or services.
struct Phase5Preview: View {
    let scenario: Phase5DemoScenario

    var body: some View {
        let navigation = Self.navigation(for: scenario)
        Group {
            switch scenario {
            case .search, .prefill, .searchEmpty, .searchLarge:
                SearchView(
                    navigation: navigation,
                    loadDemoContent: { await Phase5PreviewData.content(for: scenario) })
            default:
                SettingsView(initialPath: Phase5PreviewData.settingsPath(for: scenario))
            }
        }
        .environment(PreviewData.scheduleStore())
        .environment(PreviewData.preferencesStore(Phase5PreviewData.preferences(for: scenario)))
        .environment(PreviewData.demoSourcesStore())
        .environment(PreviewData.matchStore())
        .environment(PlaybackCoordinator.preview())
        .preferredColorScheme(Phase5PreviewData.preferences(for: scenario).appearance.colorScheme)
    }

    @MainActor static func navigation(for scenario: Phase5DemoScenario) -> SearchNavigationState {
        let state = SearchNavigationState()
        let query = Phase5PreviewData.query(for: scenario)
        if !query.isEmpty { state.open(query) }
        return state
    }
}

#Preview("Phase 5 – search") { Phase5Preview(scenario: .search) }
#Preview("Phase 5 – prefill") { Phase5Preview(scenario: .prefill) }
#Preview("Phase 5 – no results") { Phase5Preview(scenario: .searchEmpty) }
#Preview("Phase 5 – 100k channels") { Phase5Preview(scenario: .searchLarge) }
#Preview("Phase 5 – favorites") { Phase5Preview(scenario: .favorites) }
#Preview("Phase 5 – hidden leagues") { Phase5Preview(scenario: .hidden) }
#Preview("Phase 5 – league order") { Phase5Preview(scenario: .order) }
#Preview("Phase 5 – light") { Phase5Preview(scenario: .appearanceLight) }
#Preview("Phase 5 – dark") { Phase5Preview(scenario: .appearanceDark) }
#Preview("Phase 5 – About") { Phase5Preview(scenario: .about) }
#Preview("Phase 5 – license") { Phase5Preview(scenario: .license) }

/// Nil-logo badge/gradient contrast, local to each card (no global override).
private struct NilLogoPreview: View {
    var body: some View {
        NavigationStack {
            List {
                HeroGameCard(game: Phase5PreviewData.nilLogoGame, isFavorite: false)
                CompactGameCard(game: Phase5PreviewData.nilLogoGame)
            }
        }
        .environment(PreviewData.matchStore())
        .environment(PreviewData.demoSourcesStore())
        .environment(PreviewData.preferencesStore())
        .environment(PreviewData.scheduleStore())
        .environment(PlaybackCoordinator.preview())
    }
}

#Preview("Phase 5 – nil logos, light") { NilLogoPreview().preferredColorScheme(.light) }
#Preview("Phase 5 – nil logos, dark") { NilLogoPreview().preferredColorScheme(.dark) }
#endif
