import SwiftUI
import SpotterModels

/// Shows how many of the user's streams match a game. Hidden when no source is enabled,
/// while matching is pending, for final games, and when the count is zero.
struct StreamCountLabel: View {
    enum Style { case hero, compact }

    let game: Game
    let style: Style
    /// The leading "·" joins the count to a meta line; a stacked layout drops it.
    var showsSeparator = true

    @Environment(MatchStore.self) private var matchStore
    @Environment(SourcesStore.self) private var sourcesStore

    var body: some View {
        if let count = Self.visibleCount(for: game, matchStore: matchStore, sourcesStore: sourcesStore) {
            switch style {
            case .hero:
                if let text = Self.text(count: count) { Text(showsSeparator ? "· \(text) ›" : "\(text) ›") }
            case .compact:
                Label("\(count)", systemImage: "play.tv")
            }
        }
    }

    /// Pure visibility rule: the count to show, or nil when it should be hidden.
    static func visibleCount(hasEnabledSources: Bool, isPending: Bool, state: GameState, count: Int) -> Int? {
        guard hasEnabledSources, !isPending, state != .final, count > 0 else { return nil }
        return count
    }

    /// Count to show on the card, or nil when it should be hidden.
    static func visibleCount(
        for game: Game, matchStore: MatchStore, sourcesStore: SourcesStore
    ) -> Int? {
        visibleCount(
            hasEnabledSources: sourcesStore.hasEnabledSources,
            isPending: matchStore.isPending(gameID: game.id, currentContentRevision: sourcesStore.contentRevision),
            state: game.status.state,
            count: matchStore.matches(for: game.id)?.streamCount ?? 0)
    }

    static func text(count: Int) -> String? {
        switch count {
        case ..<1: nil
        case 1: String(localized: "1 stream")
        default: String(localized: "\(count) streams")
        }
    }
}
