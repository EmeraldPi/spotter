import Foundation
import SpotterModels

/// The `spotter.v1.preferences` body: each preference field as its own stamped CRDT, so concurrent edits to
/// different fields never clobber each other.
///
/// - Favorites and hidden leagues are element sets (a removal beats an older add; a re-add after a removal wins).
/// - Favorite order, league order, appearance and each refresh interval are independent LWW registers.
/// - Nothing outside these fields is representable, which is what the wire allowlist test pins.
public struct PreferencesSyncDocument: Codable, Sendable, Equatable {
    public var favorites: LWWElementSet<TeamKey, FavoriteTeam>
    public var favoriteOrder: LWWRegister<[TeamKey]>
    public var hiddenLeagues: LWWElementSet<String, Bool>
    public var leagueOrder: LWWRegister<[String]> {
        didSet { repairMembers() }
    }
    /// Every league ID any replica ever placed in an order (grow-only, sorted, unique). The register keeps only
    /// the winner's order, so the losing side's extra IDs live here and the projection appends them; storing
    /// them in the register instead would make merge non-associative.
    ///
    /// Invariant: always sorted, unique and a superset of `leagueOrder.value`. Setters, `init` and decoding all
    /// enforce it, because merge relies on it for associativity.
    public var leagueOrderMembers: [String] {
        didSet { repairMembers() }
    }
    public var appearance: LWWRegister<AppearancePreference>
    public var channelsHours: LWWRegister<Int>
    public var guideHours: LWWRegister<Int>

    public init(
        favorites: LWWElementSet<TeamKey, FavoriteTeam>,
        favoriteOrder: LWWRegister<[TeamKey]>,
        hiddenLeagues: LWWElementSet<String, Bool>,
        leagueOrder: LWWRegister<[String]>,
        leagueOrderMembers: [String] = [],
        appearance: LWWRegister<AppearancePreference>,
        channelsHours: LWWRegister<Int>,
        guideHours: LWWRegister<Int>
    ) {
        self.favorites = favorites
        self.favoriteOrder = favoriteOrder
        self.hiddenLeagues = hiddenLeagues
        self.leagueOrder = leagueOrder
        self.leagueOrderMembers = Array(Set(leagueOrderMembers).union(leagueOrder.value)).sorted()
        self.appearance = appearance
        self.channelsHours = channelsHours
        self.guideHours = guideHours
    }

    private mutating func repairMembers() {
        let repaired = Array(Set(leagueOrderMembers).union(leagueOrder.value)).sorted()
        if repaired != leagueOrderMembers { leagueOrderMembers = repaired }
    }

    private enum CodingKeys: String, CodingKey {
        case favorites, favoriteOrder, hiddenLeagues, leagueOrder, leagueOrderMembers, appearance
        case channelsHours, guideHours
    }

    /// Decoding completes the member list from the order register, so a damaged or older payload cannot break
    /// the invariant.
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            favorites: try c.decode(LWWElementSet<TeamKey, FavoriteTeam>.self, forKey: .favorites),
            favoriteOrder: try c.decode(LWWRegister<[TeamKey]>.self, forKey: .favoriteOrder),
            hiddenLeagues: try c.decode(LWWElementSet<String, Bool>.self, forKey: .hiddenLeagues),
            leagueOrder: try c.decode(LWWRegister<[String]>.self, forKey: .leagueOrder),
            leagueOrderMembers: try c.decodeIfPresent([String].self, forKey: .leagueOrderMembers) ?? [],
            appearance: try c.decode(LWWRegister<AppearancePreference>.self, forKey: .appearance),
            channelsHours: try c.decode(LWWRegister<Int>.self, forKey: .channelsHours),
            guideHours: try c.decode(LWWRegister<Int>.self, forKey: .guideHours))
    }

    /// Every field written at `stamp`. For a device that has no cloud copy to join; a device that does should
    /// use `joining(_:stamp:)` on the cloud document instead, so its defaults never outrank cloud values.
    public static func seeded(from preferences: Preferences, stamp: SyncStamp) -> PreferencesSyncDocument {
        var favorites = LWWElementSet<TeamKey, FavoriteTeam>()
        for team in preferences.favoriteTeams where favorites.live[team.key] == nil {
            favorites.insert(team, for: team.key, at: stamp)
        }
        var hidden = LWWElementSet<String, Bool>()
        for id in preferences.hiddenLeagueIDs { hidden.insert(true, for: id, at: stamp) }
        return PreferencesSyncDocument(
            favorites: favorites,
            favoriteOrder: LWWRegister(value: Self.uniqueKeys(preferences.favoriteTeams.map(\.key)), stamp: stamp),
            hiddenLeagues: hidden,
            leagueOrder: LWWRegister(value: preferences.leagueOrder, stamp: stamp),
            appearance: LWWRegister(value: preferences.appearance, stamp: stamp),
            channelsHours: LWWRegister(value: preferences.refreshIntervals.channelsHours, stamp: stamp),
            guideHours: LWWRegister(value: preferences.refreshIntervals.guideHours, stamp: stamp))
    }

    /// The document after a local edit `from` → `to`, stamping ONLY the fields that changed so every other
    /// field keeps its stamp (an unrelated stale edit can still lose or win on its own merits).
    public func recording(from: Preferences, to: Preferences, stamp: SyncStamp) -> PreferencesSyncDocument {
        var doc = self

        let oldTeams = Dictionary(from.favoriteTeams.map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first })
        let newTeams = Dictionary(to.favoriteTeams.map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first })
        for (key, team) in newTeams where oldTeams[key] != team {
            doc.favorites.insert(team, for: key, at: stamp)
        }
        for key in oldTeams.keys where newTeams[key] == nil {
            doc.favorites.remove(key, at: stamp)
        }

        // A pure removal leaves the relative order of what remains untouched, so it does not restamp the order.
        let oldKeys = Self.uniqueKeys(from.favoriteTeams.map(\.key))
        let newKeys = Self.uniqueKeys(to.favoriteTeams.map(\.key))
        if newKeys != oldKeys.filter({ newTeams[$0] != nil }) {
            doc.favoriteOrder = LWWRegister(value: newKeys, stamp: stamp)
        }

        for id in to.hiddenLeagueIDs.subtracting(from.hiddenLeagueIDs) { doc.hiddenLeagues.insert(true, for: id, at: stamp) }
        for id in from.hiddenLeagueIDs.subtracting(to.hiddenLeagueIDs) { doc.hiddenLeagues.remove(id, at: stamp) }

        if to.leagueOrder != from.leagueOrder {
            doc.leagueOrder = LWWRegister(value: to.leagueOrder, stamp: stamp)
            doc.leagueOrderMembers = Array(Set(doc.leagueOrderMembers).union(to.leagueOrder)).sorted()
        }
        if to.appearance != from.appearance {
            doc.appearance = LWWRegister(value: to.appearance, stamp: stamp)
        }
        if to.refreshIntervals.channelsHours != from.refreshIntervals.channelsHours {
            doc.channelsHours = LWWRegister(value: to.refreshIntervals.channelsHours, stamp: stamp)
        }
        if to.refreshIntervals.guideHours != from.refreshIntervals.guideHours {
            doc.guideHours = LWWRegister(value: to.refreshIntervals.guideHours, stamp: stamp)
        }
        return doc
    }

    /// First join of a device that already has local preferences to an existing cloud document (`self`).
    /// Favorites and hidden leagues are UNIONED (absence is never deletion); local-only entries are added at
    /// `stamp`. Orders keep the cloud order with local-only IDs appended (restamped only when something was
    /// appended). Appearance and intervals keep the cloud's established values, except where the cloud holds only a
    /// zero-stamp seed of the field's default and the local value is not the default (then the local value wins).
    public func joining(_ local: Preferences, stamp: SyncStamp) -> PreferencesSyncDocument {
        var doc = self
        // Baseline on what the cloud actually shows (the projection), not the raw winning registers: IDs that
        // appear only through the extras rule must not count as local-only.
        let cloud = preferences
        let cloudFavoriteKeys = Set(cloud.favoriteTeams.map(\.key))
        var addedTeams: [TeamKey] = []
        for team in local.favoriteTeams where !cloudFavoriteKeys.contains(team.key) {
            if doc.favorites.live[team.key] == nil { doc.favorites.insert(team, for: team.key, at: stamp) }
            // Only an addition that is live after tombstone filtering counts: a newer removal keeps it removed
            // and must not touch the order.
            if doc.favorites.live[team.key] != nil { addedTeams.append(team.key) }
        }
        for id in local.hiddenLeagueIDs where doc.hiddenLeagues.live[id] == nil {
            doc.hiddenLeagues.insert(true, for: id, at: stamp)
        }
        let newKeys = Self.unique(addedTeams)
        if !newKeys.isEmpty {
            doc.favoriteOrder = LWWRegister(value: cloud.favoriteTeams.map(\.key) + newKeys, stamp: stamp)
        }
        let cloudLeagues = Set(cloud.leagueOrder)
        let extraLeagues = Self.unique(local.leagueOrder).filter { !cloudLeagues.contains($0) }
        if !extraLeagues.isEmpty {
            doc.leagueOrder = LWWRegister(value: cloud.leagueOrder + extraLeagues, stamp: stamp)
        }
        // A scalar the cloud holds only as a zero-stamp SEED of the field's default is not an established choice:
        // a non-default local value is adopted at the join stamp. Real-stamped cloud values stay established.
        if Self.isSeedDefault(doc.appearance, default: AppearancePreference.system), local.appearance != .system {
            doc.appearance = LWWRegister(value: local.appearance, stamp: stamp)
        }
        if Self.isSeedDefault(doc.channelsHours, default: SourceRefreshIntervals.defaultChannelsHours),
            local.refreshIntervals.channelsHours != SourceRefreshIntervals.defaultChannelsHours
        {
            doc.channelsHours = LWWRegister(value: local.refreshIntervals.channelsHours, stamp: stamp)
        }
        if Self.isSeedDefault(doc.guideHours, default: SourceRefreshIntervals.defaultGuideHours),
            local.refreshIntervals.guideHours != SourceRefreshIntervals.defaultGuideHours
        {
            doc.guideHours = LWWRegister(value: local.refreshIntervals.guideHours, stamp: stamp)
        }
        return doc
    }

    /// A register written as a seed (zero stamp) that still holds the field's default.
    static func isSeedDefault<T: Equatable>(_ register: LWWRegister<T>, default value: T) -> Bool {
        register.stamp.millis == 0 && register.value == value
    }

    /// The local `Preferences` this document projects to. Favorites follow `favoriteOrder` (live ones only),
    /// then any live favorite the order doesn't name, sorted by key. League order is the winner's order, then every
    /// other known league ID, sorted. Intervals are rebuilt through
    /// `SourceRefreshIntervals`, so an out-of-range wire value falls back to that field's default.
    public var preferences: Preferences {
        let live = favorites.live
        var ordered: [FavoriteTeam] = []
        var placed = Set<TeamKey>()
        for key in favoriteOrder.value {
            if let team = live[key], placed.insert(key).inserted { ordered.append(team) }
        }
        let rest = live.filter { !placed.contains($0.key) }
            .sorted { ($0.key.leagueID, $0.key.teamID) < ($1.key.leagueID, $1.key.teamID) }
            .map(\.value)
        return Preferences(
            favoriteTeams: ordered + rest,
            hiddenLeagueIDs: Set(hiddenLeagues.live.keys),
            leagueOrder: leagueOrder.value + Set(leagueOrderMembers).subtracting(leagueOrder.value).sorted(),
            appearance: appearance.value,
            refreshIntervals: SourceRefreshIntervals(
                channelsHours: channelsHours.value, guideHours: guideHours.value))
    }

    static func uniqueKeys(_ keys: [TeamKey]) -> [TeamKey] { unique(keys) }

    static func unique<T: Hashable>(_ values: [T]) -> [T] {
        var seen = Set<T>()
        return values.filter { seen.insert($0).inserted }
    }
}
