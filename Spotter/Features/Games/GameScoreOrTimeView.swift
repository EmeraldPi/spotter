import SwiftUI
import SpotterModels

struct GameScoreOrTimeView: View {
    let game: Game
    let scoreFont: Font
    let timeFont: Font
    var startFormat: Date.FormatStyle? = nil

    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.staleLiveGameIDs) private var staleLiveGameIDs
    @Environment(\.feedNowForLiveCards) private var feedNow

    private var presentationNow: Date { feedNow ?? .now }
    private var scoreText: String {
        guard let tennis = TennisCardScore(game, now: presentationNow) else {
            return "\(game.away.scoreText) – \(game.home.scoreText)"
        }
        return tennis.sets.isEmpty ? "–" : tennis.line
    }
    private var accessibilityText: String {
        game.accessibilitySummary(
            at: presentationNow,
            isUpdateDelayed: game.isUpdateDelayed(in: staleLiveGameIDs, at: presentationNow))
    }

    var body: some View {
        if game.showsScore {
            Text(scoreText)
                .font(scoreFont.weight(.bold))
                .monospacedDigit()
                .minimumScaleFactor(typeSize.isAccessibilitySize ? 0.4 : 0.6)
                .lineLimit(1)
                .accessibilityLabel(accessibilityText)
        } else {
            Text(startFormat.map { game.startDate.formatted($0) } ?? game.startTimeText)
                .font(timeFont.weight(.semibold))
                .multilineTextAlignment(.center)
                .accessibilityLabel(accessibilityText)
        }
    }
}
