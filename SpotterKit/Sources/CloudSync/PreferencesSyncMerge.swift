import Foundation
import SpotterModels

extension PreferencesSyncDocument {
    /// Commutative, associative and idempotent merge of two replicas: every field is a plain LWW register, an
    /// element set or a grow-only set.
    public func merged(with other: PreferencesSyncDocument) -> PreferencesSyncDocument {
        PreferencesSyncDocument(
            favorites: favorites.merged(with: other.favorites),
            favoriteOrder: favoriteOrder.merged(with: other.favoriteOrder),
            hiddenLeagues: hiddenLeagues.merged(with: other.hiddenLeagues),
            leagueOrder: leagueOrder.merged(with: other.leagueOrder),
            leagueOrderMembers: Array(Set(leagueOrderMembers).union(other.leagueOrderMembers)).sorted(),
            appearance: appearance.merged(with: other.appearance),
            channelsHours: channelsHours.merged(with: other.channelsHours),
            guideHours: guideHours.merged(with: other.guideHours))
    }
}
