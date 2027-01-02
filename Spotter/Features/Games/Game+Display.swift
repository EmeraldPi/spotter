import Foundation
import SpotterModels
import SwiftUI

extension EnvironmentValues {
    /// Game IDs whose live coverage is stale (repeated completed poll misses). Default empty everywhere,
    /// so previews and screens that do not set it keep plain live treatment.
    @Entry var staleLiveGameIDs: Set<String> = []
    /// The feed's explicit `now` for card live decisions; nil means the real clock.
    @Entry var feedNowForLiveCards: Date? = nil
}

extension Competitor {
    var favoriteTeam: FavoriteTeam {
        FavoriteTeam(key: key, displayName: displayName, abbreviation: abbreviation)
    }

    var scoreText: String { score ?? "–" }
}

extension Game {
    var showsScore: Bool { status.state == .live || status.state == .final }

    /// The live badge's period or clock; tennis reads "Set 3" like the compact cards, not ESPN's "3rd".
    var liveBadgeText: String {
        guard league.sport == .tennis, let set = TennisCardScore.setNumber(in: status.shortDetail) else {
            return status.shortDetail
        }
        return "Set \(set)"
    }

    var startTimeText: String { startDate.formatted(date: .omitted, time: .shortened) }

    /// First national broadcast, else first local one.
    var primaryBroadcastName: String? {
        (nationalBroadcasts.first ?? localBroadcasts.first)?.shortName
    }

    func involvesFavorite(in preferences: Preferences) -> Bool {
        preferences.isFavorite(home.key) || preferences.isFavorite(away.key)
    }

    /// Whether this raw-live game (still inside its sport ceiling) is coverage-stale at `now`.
    func isUpdateDelayed(in staleLiveGameIDs: Set<String>, at now: Date) -> Bool {
        status.state == .live && isLive(at: now) && staleLiveGameIDs.contains(id)
    }

    /// Live for presentation at `now`: inside the validity ceiling and not coverage-stale.
    func isEffectivelyLive(at now: Date, staleLiveGameIDs: Set<String>) -> Bool {
        isLive(at: now) && !isUpdateDelayed(in: staleLiveGameIDs, at: now)
    }

    /// Live clock/period text. An expired raw-live game (frozen past its sport's ceiling) keeps its cached scores
    /// elsewhere but shows no live detail, so this is `""` for it. A coverage-stale game shows the delay instead.
    func liveDetailText(at now: Date = .now, abbreviated: Bool, isUpdateDelayed: Bool) -> String {
        if isUpdateDelayed { return "Update delayed" }
        if status.state == .live && !isLive(at: now) { return "" }
        return abbreviated ? status.shortDetail : status.detail
    }

    func liveDetailText(at now: Date = .now, abbreviated: Bool) -> String {
        liveDetailText(at: now, abbreviated: abbreviated, isUpdateDelayed: false)
    }

    var accessibilitySummary: String { accessibilitySummary(at: .now) }

    func accessibilitySummary(at now: Date, isUpdateDelayed: Bool) -> String {
        if let tennis = TennisCardScore(self, now: now, delayed: isUpdateDelayed) { return tennis.summary }
        if isUpdateDelayed {
            return "\(away.shortName) \(away.scoreText), \(home.shortName) \(home.scoreText), update delayed"
        }
        return accessibilitySummary(at: now)
    }

    func accessibilitySummary(at now: Date) -> String {
        if let tennis = TennisCardScore(self, now: now) { return tennis.summary }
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
