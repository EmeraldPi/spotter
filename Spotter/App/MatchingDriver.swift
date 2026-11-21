import Matching
import SwiftUI

/// Rematches whenever games, source content or overrides change, and every 5 minutes (guide windows move with time).
struct MatchingDriver: ViewModifier {
    @Environment(ScheduleStore.self) private var scheduleStore
    @Environment(SourcesStore.self) private var sourcesStore
    @Environment(MatchStore.self) private var matchStore
    var isEnabled = true

    /// Fixed rematch cadence; not a user setting and unrelated to the IPTV refresh ages.
    static let rematchInterval: Duration = .seconds(300)

    func body(content: Content) -> some View {
        content.task(id: trigger) {
            guard isEnabled, trigger.ready else { return }
            while !Task.isCancelled {
                await matchStore.update(
                    games: scheduleStore.games, contentRevision: sourcesStore.contentRevision,
                    loadContent: { await sourcesStore.matchContent() })
                try? await Task.sleep(for: Self.rematchInterval)
            }
        }
    }

    private var trigger: MatchTrigger {
        MatchTrigger(
            ready: scheduleStore.hasLoaded && sourcesStore.hasLoaded && matchStore.hasLoadedOverrides,
            gamesSignature: MatchSignature.of(scheduleStore.games),
            contentRevision: sourcesStore.contentRevision,
            overridesRevision: matchStore.overridesRevision)
    }
}
