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

    /// Live clock/period text. An expired raw-live game (frozen past its sport's ceiling) keeps its cached scores
    /// elsewhere but shows no live detail, so this is `""` for it.
    func liveDetailText(at now: Date = .now, abbreviated: Bool) -> String {
        if status.state == .live && !isLive(at: now) { return "" }
        return abbreviated ? status.shortDetail : status.detail
    }

    var accessibilitySummary: String { accessibilitySummary(at: .now) }

    func accessibilitySummary(at now: Date) -> String {
        let scores = "\(away.shortName) \(away.scoreText), \(home.shortName) \(home.scoreText)"
        switch status.state {
        case .live where isLive(at: now):
            return "\(scores), live, \(status.detail)"
        case .live:
            // Expired: cached scores only, no "live" and no frozen detail.
            return scores
        case .final:
            return "\(scores), \(status.detail)"
        case .scheduled, .unknown:
            return "\(away.shortName) at \(home.shortName), \(startTimeText)"
        }
    }
}
