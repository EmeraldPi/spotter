import Foundation
import SpotterModels

extension Competitor {
    var favoriteTeam: FavoriteTeam {
        FavoriteTeam(key: key, displayName: displayName, abbreviation: abbreviation)
    }

    var scoreText: String { score ?? "–" }
}

extension Game {
    var showsScore: Bool { status.state == .live || status.state == .final }

    var startTimeText: String { startDate.formatted(date: .omitted, time: .shortened) }

    /// First national broadcast, else first local one.
    var primaryBroadcastName: String? {
        (nationalBroadcasts.first ?? localBroadcasts.first)?.shortName
    }

    func involvesFavorite(in preferences: Preferences) -> Bool {
        preferences.isFavorite(home.key) || preferences.isFavorite(away.key)
    }

    var accessibilitySummary: String {
        switch status.state {
        case .live:
            "\(away.shortName) \(away.scoreText), \(home.shortName) \(home.scoreText), live, \(status.detail)"
        case .final:
            "\(away.shortName) \(away.scoreText), \(home.shortName) \(home.scoreText), \(status.detail)"
        case .scheduled, .unknown:
            "\(away.shortName) at \(home.shortName), \(startTimeText)"
        }
    }
}
