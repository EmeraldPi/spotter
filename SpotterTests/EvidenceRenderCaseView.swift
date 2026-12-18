import SpotterFeed
import SpotterModels
import SpotterSearch
import SwiftUI
@testable import Spotter

/// One case's view with the same six root environment values `SpotterApp` injects. Stores are built once in `init`.
struct EvidenceRenderCaseView: View {
    let renderCase: EvidenceRenderCase

    @State private var scheduleStore: ScheduleStore
    @State private var preferencesStore = PreviewData.preferencesStore()
    @State private var sourcesStore = PreviewData.demoSourcesStore()
    @State private var matchStore = PreviewData.matchStore()
    @State private var coordinator = PlaybackCoordinator.preview()
    @State private var logoCache = ChannelLogoCache(loader: EvidenceOfflineLoader())

    init(renderCase: EvidenceRenderCase) {
        self.renderCase = renderCase
        let now = Date.now
        let store: ScheduleStore
        switch renderCase {
        case .ghostBeforeCutoffAX3Light:
            store = GhostGuardPreviewData.scheduleStore(games: Array(GhostGuardPreviewData.previewGames(now: now).prefix(1)))
        case .ghostAtCutoffAX3Dark:
            store = GhostGuardPreviewData.scheduleStore(
                games: Array(GhostGuardPreviewData.previewGames(now: now, soccerAge: 4 * 3600).prefix(1)))
        case .ghostMMAAX3Light:
            store = GhostGuardPreviewData.scheduleStore(games: Array(GhostGuardPreviewData.previewGames(now: now).suffix(1)))
        case .diagnosticsRecoveredAX3Light: store = GhostGuardPreviewData.diagnosticsStore(.recovered)
        case .diagnosticsEmptyAX3Dark: store = GhostGuardPreviewData.diagnosticsStore(.empty)
        case .diagnosticsBothFailedAX3Light, .diagnosticsBothFailedAX3Dark:
            store = GhostGuardPreviewData.diagnosticsStore(.bothFailed)
        case .diagnosticsLandscapeDark: store = GhostGuardPreviewData.diagnosticsStore(.recovered)
        default: store = PreviewData.scheduleStore()
        }
        _scheduleStore = State(initialValue: store)
        if renderCase == .multiviewLandscapeLight {
            // Four fake-engine tiles at the expanded (landscape) viewport limit.
            let coordinator = PlaybackCoordinator.preview()
            coordinator.applyContext(selectedTab: .multiview, scenePhase: .active, visibleLimit: 4)
            coordinator.seedMultiviewDemo(.four)
            _coordinator = State(initialValue: coordinator)
        }
    }

    var body: some View {
        content
            .environment(scheduleStore)
            .environment(preferencesStore)
            .environment(sourcesStore)
            .environment(matchStore)
            .environment(coordinator)
            .environment(\.channelLogoCache, logoCache)
    }

    @ViewBuilder private var content: some View {
        let game = Phase5PreviewData.nilLogoGame
        switch renderCase {
        case .nilLogoCardsLight, .nilLogoCardsDark, .nilLogoCardsAX3Dark:
            NavigationStack {
                List {
                    HeroGameCard(game: game, isFavorite: false)
                    CompactGameCard(game: game)
                }
            }
        case .gameHeaderNilLogoLight, .gameHeaderNilLogoDark:
            GameHeaderView(game: game)
        case .searchTeamFallbackLight, .searchTeamFallbackDark:
            List {
                SearchTeamRow(result: TeamSearchResult(team: game.away.favoriteTeam, league: game.league, nextGame: nil))
            }
        case .gamesCouldntLoadLight, .gamesCouldntLoadDark, .gamesCouldntLoadAX3Light:
            GamesEmptyState(
                presentation: .unavailable("Couldn't reach ESPN."), day: .today, filter: .constant(FeedFilter()), retry: {})
        case .ghostBeforeCutoffAX3Light, .ghostAtCutoffAX3Dark, .ghostMMAAX3Light, .gamesLandscapeDark:
            GamesView()
        case .multiviewLandscapeLight:
            MultiviewView()
        case .diagnosticsRecoveredAX3Light, .diagnosticsEmptyAX3Dark, .diagnosticsBothFailedAX3Light,
            .diagnosticsBothFailedAX3Dark, .diagnosticsLandscapeDark:
            NavigationStack { ScheduleDiagnosticsView() }
        }
    }
}
