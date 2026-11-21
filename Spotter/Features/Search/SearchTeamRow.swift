import SwiftUI
import SpotterModels
import SpotterSearch

/// A team with a link to its next game and an independent favorite star. The two never share one action.
struct SearchTeamRow: View {
    let result: TeamSearchResult

    @Environment(PreferencesStore.self) private var preferencesStore

    var body: some View {
        let isFavorite = preferencesStore.preferences.isFavorite(result.team.key)
        HStack(spacing: 8) {
            if let game = result.nextGame {
                NavigationLink(value: SearchRoute(gameID: game.id)) { content(nextGame: game) }
                    .navigationLinkIndicatorVisibility(.hidden)
            } else {
                content(nextGame: nil)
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

    private func content(nextGame: Game?) -> some View {
        HStack(spacing: 12) {
            Group {
                if let competitor = nextGame.flatMap({ [$0.away, $0.home].first { $0.key == result.team.key } }) {
                    TeamLogoView(competitor: competitor, size: 32)
                } else {
                    Text(result.team.abbreviation.prefix(3))
                        .font(.caption.weight(.bold))
                        .minimumScaleFactor(0.5)
                        .lineLimit(1)
                        .foregroundStyle(.primary)
                        .frame(width: 32, height: 32)
                        .background(.fill.tertiary, in: .circle)
                }
            }
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(result.team.displayName).font(.body).lineLimit(2)
                if let game = nextGame {
                    HStack(spacing: 6) {
                        Text(game.shortName)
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
            nextGame.map { "\(result.team.displayName), \(result.league.name), next: \($0.accessibilitySummary)" }
                ?? "\(result.team.displayName), \(result.league.name), no upcoming game today or tomorrow")
    }
}
