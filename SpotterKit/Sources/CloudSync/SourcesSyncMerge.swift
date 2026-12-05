import Foundation
import SpotterModels

extension SourcesSyncDocument {
    /// Commutative, associative and idempotent join of two replicas.
    public func merged(with other: SourcesSyncDocument) -> SourcesSyncDocument {
        var records = self.records
        for (id, record) in other.records {
            records[id] = records[id].map { $0.merged(with: record) } ?? record
        }
        var tombstones = self.tombstones
        for (id, stamp) in other.tombstones { tombstones[id] = max(tombstones[id] ?? stamp, stamp) }
        return SourcesSyncDocument(records: records, tombstones: tombstones, order: order.merged(with: other.order))
    }
}

public enum SourcesSyncMerge {
    /// Merges `remote` into `local`.
    ///
    /// - `effects` describe what changes for THIS device, so they are computed against the local document.
    /// - `conflicts` need a shared `base` (nil base → none) and are limited to name/kind/xtreamServer/
    ///   xtreamUsername of a source live on both sides AND in the base (a record deleted in the base is no
    ///   shared ancestor: last-writer-wins decides silently), where BOTH sides moved away from the
    ///   base to different values. The merged value stays the last-writer-wins winner. A row whose two display
    ///   strings are identical (for example servers that differ only in port) is not worth showing and is skipped.
    public static func merge(
        local: SourcesSyncDocument, remote: SourcesSyncDocument, base: SourcesSyncDocument?, now: Date
    ) -> (merged: SourcesSyncDocument, effects: SourceSyncEffects, conflicts: [SyncConflict]) {
        let merged = local.merged(with: remote)
        return (merged, effects(local: local, merged: merged), conflicts(local: local, remote: remote, base: base, merged: merged, now: now))
    }

    static func effects(local: SourcesSyncDocument, merged: SourcesSyncDocument) -> SourceSyncEffects {
        let before = local.sources
        let after = merged.sources
        let beforeByID = Dictionary(before.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let afterByID = Dictionary(after.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var effects = SourceSyncEffects()
        effects.added = Set(afterByID.keys).subtracting(beforeByID.keys)
        effects.deleted = Set(beforeByID.keys).subtracting(afterByID.keys)
        for (id, new) in afterByID {
            guard let old = beforeByID[id] else { continue }
            if old.kind != new.kind || old.xtreamServer != new.xtreamServer
                || old.xtreamUsername != new.xtreamUsername || old.hasGuideOverride != new.hasGuideOverride {
                effects.connectionChanged.insert(id)
            }
            if old.name != new.name { effects.renamed.insert(id) }
            if old.isEnabled != new.isEnabled { effects.enabledChanged.insert(id) }
        }
        let common = Set(beforeByID.keys).intersection(afterByID.keys)
        effects.reordered = before.map(\.id).filter(common.contains) != after.map(\.id).filter(common.contains)
        return effects
    }

    static func conflicts(
        local: SourcesSyncDocument, remote: SourcesSyncDocument, base: SourcesSyncDocument?,
        merged: SourcesSyncDocument, now: Date
    ) -> [SyncConflict] {
        guard let base else { return [] }
        var result: [SyncConflict] = []
        for source in merged.sources.sorted(by: { $0.id.rawValue.uuidString < $1.id.rawValue.uuidString }) {
            guard let l = local.records[source.id], let r = remote.records[source.id],
                  let b = base.records[source.id], let m = merged.records[source.id],
                  local.isLive(l), remote.isLive(r), base.isLive(b) else { continue }
            func add<V: Equatable>(
                _ field: SyncConflictField, _ pick: (SourceSyncRecord) -> V, _ display: (V) -> String
            ) {
                let lv = pick(l), rv = pick(r), bv = pick(b), mv = pick(m)
                guard lv != bv, rv != bv, lv != rv else { return }
                let kept = display(mv), other = display(lv == mv ? rv : lv)
                guard kept != other else { return }
                result.append(SyncConflict(sourceID: source.id, field: field, kept: kept, other: other, detectedAt: now))
            }
            add(.name, { $0.name.value }, { SyncConflict.displayText($0) })
            add(.kind, { $0.kind.value }, { $0.rawValue })
            add(.xtreamServer, { $0.xtreamServer.value }, { SyncConflict.displayServer($0) })
            add(.xtreamUsername, { $0.xtreamUsername.value }, { SyncConflict.displayText($0) })
        }
        return result
    }
}
