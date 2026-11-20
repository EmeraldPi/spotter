import Foundation
import SpotterModels

/// The one-line score/status text over a Multiview tile. Pure, so it is testable without rendering.
/// A missing score is "—", never an invented zero. The channel name is shown separately by the tile.
enum MultiviewScoreOverlay {
    static func text(game: Game?, timeZone: TimeZone = .current, locale: Locale = .current) -> String {
        guard let game else { return "Live channel" }
        switch game.status.state {
        case .live, .final:
            let score =
                "\(game.away.abbreviation) \(game.away.score ?? "—") – \(game.home.abbreviation) \(game.home.score ?? "—")"
            let detail = game.status.shortDetail.isEmpty ? game.status.detail : game.status.shortDetail
            return detail.isEmpty ? score : "\(score) · \(detail)"
        case .scheduled, .unknown:
            var style = Date.FormatStyle(date: .omitted, time: .shortened, locale: locale, timeZone: timeZone)
            style.timeZone = timeZone
            return "\(game.away.abbreviation) at \(game.home.abbreviation) · \(game.startDate.formatted(style))"
        }
    }
}
