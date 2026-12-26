import SwiftUI
import SpotterModels
import SpotterSearch

/// A team with a link to its next game (or its latest final when none is upcoming) and an independent
/// favorite star. The two never share one action.
struct SearchTeamRow: View {
    let result: TeamSearchResult

    @Environment(PreferencesStore.self) private var preferencesStore
    @ScaledMetric(relativeTo: .body) private var badgeSide: CGFloat = 32

    var body: some View {
        let isFavorite = preferencesStore.preferences.isFavorite(result.team.key)
        HStack(spacing: 8) {
            if let game = result.nextGame ?? result.latestFinalGame {
                NavigationLink(value: SearchRoute(gameID: game.id)) {
                    content(game: game, isNext: result.nextGame != nil)
                }
                .navigationLinkIndicatorVisibility(.hidden)
            } else {
                content(game: nil, isNext: false)
            }
            Button {
                preferencesStore.toggleFavorite(result.team)
            } label: {
                Label(
                    isFavorite ? "Unfavorite \(result.team.displayName)" : "Favorite \(result.team.displayName)",
                    systemImage: isFavorite ? "star.fill" : "star")
                    .labelStyle(.iconOnly)
                    .font(.title3)
                    .foregroundStyle(isFavorite ? Color.yellow : Color.secondary)
                    .frame(minWidth: 44, minHeight: 44)
            }
            .buttonStyle(.borderless)
        }
    }

    private func content(game: Game?, isNext: Bool) -> some View {
        HStack(spacing: 12) {
            Group {
                if let competitor = game.flatMap({ [$0.away, $0.home].first { $0.key == result.team.key } }) {
                    TeamLogoView(competitor: competitor, size: 32)
                } else {
                    TeamFallbackBadge(abbreviation: result.team.abbreviation, side: badgeSide)
                        .frame(width: badgeSide, height: badgeSide)
                }
            }
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(result.team.displayName).font(.body).lineLimit(2)
                if let game {
                    HStack(spacing: 6) {
                        Text(game.matchupShortTitle)
                        GameScoreOrTimeView(
                            game: game, scoreFont: .subheadline, timeFont: .subheadline,
                            startFormat: .dateTime.weekday(.abbreviated).hour().minute())
                    }
                    .font(.subheadline)
                    .foregroundStyle(game.isLive ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary))
                } else {
                    Text("No upcoming game today or tomorrow")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(
            game.map {
                "\(result.team.displayName), \(result.league.name), \(isNext ? "next" : "final"): \($0.accessibilitySummary)"
            }
                ?? "\(result.team.displayName), \(result.league.name), no upcoming game today or tomorrow")
    }
}
