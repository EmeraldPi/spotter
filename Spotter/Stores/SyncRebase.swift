import Foundation
import SpotterModels

/// Three-way rebase of an engine outcome onto stores the user edited AFTER the engine read its snapshot.
///
/// The engine treats an outcome as applied (its baseline moves to the outcome's values), and its outcome is a
/// delta over its stored documents, so a discarded outcome can never be asked for again, and a baseline that
/// the stores never reached would later be recorded as the user "deleting" every remote change. So an outcome is
/// never written over a store that changed meanwhile, and never dropped: it is rebased. `base` is what the
/// engine saw, `theirs` the outcome's value, `mine` what the store holds now. Remote changes are kept, the
/// user's edit (the difference between `base` and `mine`) wins on conflict, and the next pass records it.
enum SyncRebase {
    static func preferences(base: Preferences, theirs: Preferences, mine: Preferences) -> Preferences {
        var result = theirs
        let baseKeys = Set(base.favoriteTeams.map(\.key)), mineKeys = Set(mine.favoriteTeams.map(\.key))
        let removed = baseKeys.subtracting(mineKeys)
        let added = mine.favoriteTeams.filter { !baseKeys.contains($0.key) }
        result.favoriteTeams = theirs.favoriteTeams.filter { !removed.contains($0.key) }
        for team in added where !result.favoriteTeams.contains(where: { $0.key == team.key }) { result.favoriteTeams.append(team) }
        let survivors = base.favoriteTeams.map(\.key).filter(mineKeys.contains)
        if survivors != mine.favoriteTeams.map(\.key).filter(baseKeys.contains) {  // the user reordered
            let order = mine.favoriteTeams.map(\.key)
            let known = result.favoriteTeams.filter { order.contains($0.key) }.sorted { order.firstIndex(of: $0.key)! < order.firstIndex(of: $1.key)! }
            result.favoriteTeams = known + result.favoriteTeams.filter { !order.contains($0.key) }
        }
        result.hiddenLeagueIDs = theirs.hiddenLeagueIDs
            .union(mine.hiddenLeagueIDs.subtracting(base.hiddenLeagueIDs))
            .subtracting(base.hiddenLeagueIDs.subtracting(mine.hiddenLeagueIDs))
        if mine.leagueOrder != base.leagueOrder {
            result.leagueOrder = mine.leagueOrder + theirs.leagueOrder.filter { !mine.leagueOrder.contains($0) }
        }
        if mine.appearance != base.appearance { result.appearance = mine.appearance }
        if mine.refreshIntervals != base.refreshIntervals { result.refreshIntervals = mine.refreshIntervals }
        return result
    }

    static func overrides(base: MatchOverrides, theirs: MatchOverrides, mine: MatchOverrides) -> MatchOverrides {
        struct PinKey: Hashable { var networkKey: String; var sourceID: SourceID }
        func key(_ pin: NetworkPin) -> PinKey { PinKey(networkKey: pin.networkKey, sourceID: pin.sourceID) }
        let baseByKey = Dictionary(base.pins.map { (key($0), $0) }, uniquingKeysWith: { first, _ in first })
        let mineByKey = Dictionary(mine.pins.map { (key($0), $0) }, uniquingKeysWith: { first, _ in first })
        let removedPins = Set(baseByKey.keys).subtracting(mineByKey.keys)
        var pins = theirs.pins.filter { !removedPins.contains(key($0)) }
        for (pinKey, pin) in mineByKey where baseByKey[pinKey] != pin {  // added or re-pointed by the user
            pins.removeAll { key($0) == pinKey }
            pins.append(pin)
        }
        struct ExclusionKey: Hashable { var gameID: String; var channelID: ChannelID }
        func key(_ exclusion: GameExclusion) -> ExclusionKey { ExclusionKey(gameID: exclusion.gameID, channelID: exclusion.channelID) }
        let baseExclusions = Set(base.exclusions.map { key($0) }), mineExclusions = Set(mine.exclusions.map { key($0) })
        var exclusions = theirs.exclusions.filter { !baseExclusions.subtracting(mineExclusions).contains(key($0)) }
        for exclusion in mine.exclusions where !baseExclusions.contains(key(exclusion)) && !exclusions.contains(where: { key($0) == key(exclusion) }) {
            exclusions.append(exclusion)
        }
        return MatchOverrides(pins: pins, exclusions: exclusions)
    }

    /// The synced source list rebased onto the live store. `theirs` is the outcome's full list, `base` what the
    /// engine saw (without sources the engine only believes were added and the store has not applied yet), `mine`
    /// the store now. A source the user REMOVED since `base` is dropped (never re-added); a field the user changed
    /// since `base` keeps the user's value, even when the remote changed it too (same-source conflict: the edit
    /// wins, the engine's baseline stays the remote value, so the next pass diffs and records exactly the edit);
    /// a user move keeps the user's order. Remote adds, renames and flips of fields the user did not touch pass
    /// through. Sources the user added locally are not in `theirs` and are never touched by the store's apply.
    static func sources(base: [Source], theirs: [Source], mine: [Source]) -> [Source] {
        let baseByID = Dictionary(base.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let mineByID = Dictionary(mine.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var result: [Source] = []
        for var source in theirs {
            guard let before = baseByID[source.id] else {
                result.append(source)  // a remote add
                continue
            }
            guard let now = mineByID[source.id] else { continue }  // the user removed it
            if now.name != before.name { source.name = now.name }
            if now.kind != before.kind { source.kind = now.kind }
            if now.xtreamServer != before.xtreamServer { source.xtreamServer = now.xtreamServer }
            if now.xtreamUsername != before.xtreamUsername { source.xtreamUsername = now.xtreamUsername }
            if now.hasGuideOverride != before.hasGuideOverride { source.hasGuideOverride = now.hasGuideOverride }
            if now.isEnabled != before.isEnabled { source.isEnabled = now.isEnabled }
            result.append(source)
        }
        let baseIDs = Set(base.map(\.id)), mineIDs = Set(mine.map(\.id))
        let kept = base.map(\.id).filter(mineIDs.contains)
        if kept != mine.map(\.id).filter(baseIDs.contains) {  // the user moved sources
            let order = mine.map(\.id)
            let userOrdered = result.filter { order.contains($0.id) }
                .sorted { order.firstIndex(of: $0.id)! < order.firstIndex(of: $1.id)! }
            result = userOrdered + result.filter { !order.contains($0.id) }
        }
        return result
    }
}
