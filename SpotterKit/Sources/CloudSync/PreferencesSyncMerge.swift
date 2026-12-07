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
            appearance: Self.mergedScalar(appearance, other.appearance, default: AppearancePreference.system),
            channelsHours: Self.mergedScalar(
                channelsHours, other.channelsHours, default: SourceRefreshIntervals.defaultChannelsHours),
            guideHours: Self.mergedScalar(guideHours, other.guideHours, default: SourceRefreshIntervals.defaultGuideHours))
    }

    /// Plain LWW, except between two SEED-stamped (zero-millis) registers, where a non-default value beats a
    /// default one in either direction (a virgin device's defaults must not erase another virgin device's choice);
    /// ties fall back to the stamp order (device UUID). Real stamps never take this path, so the order stays total.
    static func mergedScalar<T: Codable & Sendable & Equatable>(
        _ a: LWWRegister<T>, _ b: LWWRegister<T>, default value: T
    ) -> LWWRegister<T> {
        if a.stamp.millis == 0, b.stamp.millis == 0 {
            let aDefault = a.value == value, bDefault = b.value == value
            if aDefault != bDefault { return aDefault ? b : a }
        }
        return a.merged(with: b)
    }
}
