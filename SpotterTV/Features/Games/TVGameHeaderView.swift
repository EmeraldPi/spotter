import SwiftUI
import SpotterModels

struct TVGameHeaderView: View {
    let game: Game

    var body: some View {
        VStack(spacing: 20) {
            HStack {
                Text(game.league.name)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.85))
                Spacer()
                if game.isLive {
                    LiveBadge(text: game.liveBadgeText)
                }
            }
            if let tennis = TennisCardScore(game, now: .now) {
                TennisScoreGrid(game: game, score: tennis, logoSize: 56, nameFont: .headline, scoreFont: .title3) {
                    TVGameHeaderFavoriteButton(competitor: $0)
                }
            } else {
                HStack(alignment: .top) {
                    TVGameHeaderTeam(competitor: game.away)
                    GameScoreOrTimeView(game: game, scoreFont: .largeTitle, timeFont: .title3, startFormat: .dateTime.weekday(.abbreviated).hour().minute())
                        .padding(.top, 32)
                    TVGameHeaderTeam(competitor: game.home)
                }
            }
            if game.status.state == .final {
                Text(game.liveDetailText(abbreviated: false)).font(.subheadline)
            }
            VStack(spacing: 4) {
                if !game.nationalBroadcasts.isEmpty {
                    Text("National: \(game.nationalBroadcasts.map(\.shortName).formatted(.list(type: .and, width: .narrow)))")
                }
                if !game.localBroadcasts.isEmpty {
                    Text("Local: \(game.localBroadcasts.map(\.shortName).formatted(.list(type: .and, width: .narrow)))")
                }
            }
            .font(.footnote)
            .foregroundStyle(.white.opacity(0.85))
        }
        .padding(32)
        .foregroundStyle(.white)
        .background(TeamColor.gradient(for: game), in: .rect(cornerRadius: 24))
        // The gradient is always dark: logos and fallback badges inside it use the dark appearance.
        .environment(\.colorScheme, .dark)
    }
}
