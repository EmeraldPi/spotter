import SwiftUI
import SpotterModels
import SpotterSearch

/// A team with a link to its next game and an INDEPENDENT favorite star: a separate bordered focus stop to the right of the
/// card-styled link. Selecting the star never opens the game; selecting the link never toggles the favorite. The row must
/// live outside a `List` (a list cell is ONE focus stop on tvOS 27.2: the star was not reachable from the link there).
struct TVSearchTeamRow: View {
    let result: TeamSearchResult
    let index: Int

    @Environment(PreferencesStore.self) private var preferencesStore

    var body: some View {
        let isFavorite = preferencesStore.preferences.isFavorite(result.team.key)
        HStack(spacing: 24) {
            if let game = result.nextGame ?? result.latestFinalGame {
                NavigationLink(value: SearchRoute(gameID: game.id)) {
                    content(game: game, isNext: result.nextGame != nil)
                        .padding(.horizontal, 24)
                        .padding(.vertical, 16)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.card)
            } else {
                content(game: nil, isNext: false)
                    .padding(.horizontal, 24)
                    .padding(.vertical, 16)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Button {
                preferencesStore.toggleFavorite(result.team)
            } label: {
                Label(
                    isFavorite ? "Unfavorite \(result.team.displayName)" : "Favorite \(result.team.displayName)",
                    systemImage: isFavorite ? "star.fill" : "star")
                    .labelStyle(.iconOnly)
                    .foregroundStyle(isFavorite ? Color.yellow : Color.secondary)
            }
            .buttonStyle(.bordered)
            .accessibilityIdentifier("search-team-star.\(index)")
        }
    }

    private func content(game: Game?, isNext: Bool) -> some View {
        HStack(spacing: 20) {
            Group {
                if let competitor = game.flatMap({ [$0.away, $0.home].first { $0.key == result.team.key } }) {
                    TeamLogoView(competitor: competitor, size: 56)
                } else {
                    TeamFallbackBadge(abbreviation: result.team.abbreviation, side: 56)
                        .frame(width: 56, height: 56)
                }
            }
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(result.team.displayName).lineLimit(2)
                if let game {
                    HStack(spacing: 8) {
                        Text(game.matchupShortTitle)
                        GameScoreOrTimeView(
                            game: game, scoreFont: .callout, timeFont: .callout,
                            startFormat: .dateTime.weekday(.abbreviated).hour().minute())
                    }
                    .font(.callout)
                    .foregroundStyle(game.isLive ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary))
                } else {
                    Text("No upcoming game today or tomorrow")
                        .font(.callout).foregroundStyle(.secondary)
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
