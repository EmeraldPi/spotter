import SwiftUI
import SpotterModels

/// Shows how many of the user's streams match a game. Hidden when there are no sources,
/// while matching is pending, for final games, and when the count is zero.
struct StreamCountLabel: View {
    enum Style { case hero, compact }

    let game: Game
    let style: Style

    @Environment(MatchStore.self) private var matchStore
    @Environment(SourcesStore.self) private var sourcesStore

    var body: some View {
        if let count = Self.visibleCount(for: game, matchStore: matchStore, sourcesStore: sourcesStore) {
            switch style {
            case .hero:
                if let text = Self.text(count: count) { Text("· \(text) ›") }
            case .compact:
                Label("\(count)", systemImage: "play.tv")
            }
        }
    }

    /// Count to show on the card, or nil when it should be hidden.
    static func visibleCount(
        for game: Game, matchStore: MatchStore, sourcesStore: SourcesStore
    ) -> Int? {
        guard sourcesStore.hasSources, game.status.state != .final else { return nil }
        guard !matchStore.isPending(gameID: game.id, currentContentRevision: sourcesStore.contentRevision) else { return nil }
        let count = matchStore.matches(for: game.id)?.streamCount ?? 0
        return count > 0 ? count : nil
    }

    static func text(count: Int) -> String? {
        switch count {
        case ..<1: nil
        case 1: String(localized: "1 stream")
        default: String(localized: "\(count) streams")
        }
    }
}
