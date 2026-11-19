import SwiftUI
import SpotterModels

struct GameHeaderView: View {
    let game: Game

    var body: some View {
        VStack(spacing: 16) {
            HStack {
                Text(game.league.name)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.85))
                Spacer()
                if game.isLive {
                    LiveBadge(text: game.status.shortDetail)
                }
            }
            HStack(alignment: .top) {
                GameHeaderTeam(competitor: game.away)
                centerText
                GameHeaderTeam(competitor: game.home)
            }
            if game.status.state == .final {
                Text(game.status.detail).font(.subheadline)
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
        .padding(16)
        .foregroundStyle(.white)
        .background(TeamColor.gradient(for: game), in: .rect(cornerRadius: 24))
    }

    @ViewBuilder
    private var centerText: some View {
        VStack(spacing: 4) {
            if game.showsScore {
                Text("\(game.away.scoreText) – \(game.home.scoreText)")
                    .font(.largeTitle.weight(.bold))
                    .monospacedDigit()
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
            } else {
                Text(game.startDate.formatted(.dateTime.weekday(.abbreviated).hour().minute()))
                    .font(.title3.weight(.semibold))
                    .multilineTextAlignment(.center)
            }
        }
        .padding(.top, 24)
        .accessibilityLabel(game.accessibilitySummary)
    }
}

#if DEBUG
#Preview("Header – live") {
    GameHeaderView(game: PreviewData.liveGame)
        .padding()
        .environment(PreviewData.preferencesStore(PreviewData.preferences))
        .preferredColorScheme(.dark)
}

#Preview("Header – scheduled") {
    GameHeaderView(game: PreviewData.scheduledGame)
        .padding()
        .environment(PreviewData.preferencesStore())
        .preferredColorScheme(.dark)
}
#endif
