import SpotterModels
import SwiftUI

/// Feeds source and score changes to the playback coordinator. Scene, tab and viewport hooks live on the root view
/// and call `applyContext` synchronously; only the snapshot lookup here is asynchronous.
struct PlaybackDriver: ViewModifier {
    @Environment(SourcesStore.self) private var sourcesStore
    @Environment(ScheduleStore.self) private var scheduleStore
    @Environment(PlaybackCoordinator.self) private var coordinator
    var isEnabled = true
    @State private var scoreOwner = UUID()
    @State private var scoreDemand: PlaybackScoreDemand?

    private struct LookupTrigger: Equatable {
        let ready: Bool
        let contentRevision: Int
        let requested: Set<ChannelID>
    }

    func body(content: Content) -> some View {
        content
            // Restriction is immediate: it does not wait for a content reload or `contentRevision`.
            .onChange(of: enabledSources, initial: true) { _, enabled in
                guard isEnabled, let enabled else { return }
                coordinator.restrictSources(to: enabled)
            }
            .onChange(of: scheduleStore.games, initial: true) { _, games in
                guard isEnabled else { return }
                coordinator.updateGames(games)
            }
            .task(id: trigger) { await reconcileChannels() }
            .onChange(of: scoreContext, initial: true) { _, context in updateScoreDemand(context) }
            .onDisappear { scoreDemand?.release() }
    }

    /// Thin adapter: all policy lives in `PlaybackScoreDemand`; the schedule store owns the single poll timer.
    private var scoreContext: PlaybackScoreContext {
        coordinator.scoreContext.refreshed(using: scheduleStore.game(id:))
    }

    private func updateScoreDemand(_ context: PlaybackScoreContext) {
        guard isEnabled else { return }
        let demand = scoreDemand ?? PlaybackScoreDemand(owner: scoreOwner) { [scheduleStore] visible, owner in
            scheduleStore.setLiveContentVisible(visible, owner: owner)
        }
        scoreDemand = demand
        demand.update(context)
    }

    private var enabledSources: Set<SourceID>? {
        sourcesStore.hasLoaded ? Set(sourcesStore.sources.filter(\.isEnabled).map(\.id)) : nil
    }

    private var trigger: LookupTrigger {
        LookupTrigger(
            ready: sourcesStore.hasLoaded, contentRevision: sourcesStore.contentRevision,
            requested: coordinator.requestedChannelIDs)
    }

    private func reconcileChannels() async {
        let wanted = trigger
        guard isEnabled, wanted.ready, !wanted.requested.isEmpty else { return }
        let content = await sourcesStore.matchContent()
        guard !Task.isCancelled, trigger == wanted else { return }
        let lookup = await PlaybackChannelLookup.build(content: content, requestedIDs: wanted.requested)
        guard !Task.isCancelled, trigger == wanted else { return }
        coordinator.reconcileChannels(
            lookup, completeSources: PlaybackChannelLookup.completeSources(content: content))
    }
}
