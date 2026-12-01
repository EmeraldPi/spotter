import Foundation

/// Every stamp a document carries, so the engine can make its clock observe what it has seen (a fresh stamp must
/// beat every stamp it merged) and tests can check what was persisted.
enum SyncStampScan {
    static func stamps(in doc: PreferencesSyncDocument) -> [SyncStamp] {
        var out = [doc.favoriteOrder.stamp, doc.leagueOrder.stamp, doc.appearance.stamp, doc.channelsHours.stamp, doc.guideHours.stamp]
        for key in doc.favorites.live.keys { if let s = doc.favorites.stamp(for: key) { out.append(s) } }
        for key in doc.hiddenLeagues.live.keys { if let s = doc.hiddenLeagues.stamp(for: key) { out.append(s) } }
        out += doc.favorites.tombstones.map(\.stamp)
        out += doc.hiddenLeagues.tombstones.map(\.stamp)
        return out
    }

    static func stamps(in doc: SourcesSyncDocument) -> [SyncStamp] {
        var out = [doc.order.stamp]
        out += doc.records.values.map(\.latestStamp)
        out += doc.tombstones.values
        return out
    }

    static func stamps(in doc: OverridesSyncDocument) -> [SyncStamp] {
        var out: [SyncStamp] = []
        for key in doc.pins.live.keys { if let s = doc.pins.stamp(for: key) { out.append(s) } }
        out += doc.pins.tombstones.map(\.stamp)
        return out
    }

    static func newest(in doc: PreferencesSyncDocument) -> SyncStamp { stamps(in: doc).max()! }
}
