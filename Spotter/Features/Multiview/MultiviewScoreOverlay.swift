import Foundation
import SpotterModels

/// The one-line score/status text over a Multiview tile. Pure, so it is testable without rendering.
/// A missing score is "—", never an invented zero. The channel name is shown separately by the tile.
/// An expired raw-live game shows its cached scores without the frozen live detail.
enum MultiviewScoreOverlay {
    static func text(game: Game?, now: Date = .now, timeZone: TimeZone = .current, locale: Locale = .current) -> String {
        guard let game else { return "Live channel" }
        switch game.status.state {
        case .live, .final:
            let score =
                "\(game.away.abbreviation) \(game.away.score ?? "—") – \(game.home.abbreviation) \(game.home.score ?? "—")"
            let shortDetail = game.liveDetailText(at: now, abbreviated: true)
            let detail = shortDetail.isEmpty ? game.liveDetailText(at: now, abbreviated: false) : shortDetail
            return detail.isEmpty ? score : "\(score) · \(detail)"
        case .scheduled, .unknown:
            var style = Date.FormatStyle(date: .omitted, time: .shortened, locale: locale, timeZone: timeZone)
            style.timeZone = timeZone
            return "\(game.away.abbreviation) at \(game.home.abbreviation) · \(game.startDate.formatted(style))"
        }
    }
}
