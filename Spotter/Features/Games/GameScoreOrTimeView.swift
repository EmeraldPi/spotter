import SwiftUI
import SpotterModels

struct GameScoreOrTimeView: View {
    let game: Game
    let scoreFont: Font
    let timeFont: Font
    var startFormat: Date.FormatStyle? = nil

    var body: some View {
        if game.showsScore {
            Text("\(game.away.scoreText) – \(game.home.scoreText)")
                .font(scoreFont.weight(.bold))
                .monospacedDigit()
                .minimumScaleFactor(0.4)
                .lineLimit(1)
                .accessibilityLabel(game.accessibilitySummary)
        } else {
            Text(startFormat.map { game.startDate.formatted($0) } ?? game.startTimeText)
                .font(timeFont.weight(.semibold))
                .multilineTextAlignment(.center)
                .accessibilityLabel(game.accessibilitySummary)
        }
    }
}
