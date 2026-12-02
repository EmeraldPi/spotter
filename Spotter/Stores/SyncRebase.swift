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
}
