import Foundation
import SpotterModels

/// The `spotter.v1.sources` body: per-source records, explicit tombstones and one order register.
///
/// - Absence is never deletion. A record is hidden only by a tombstone strictly newer than its newest field.
/// - Merge never drops anything (it is a pure join), so it stays associative; local deletes drop the record's
///   content immediately, and `pruneTombstones` drops a tombstone together with the content it beat.
/// - Order is one register; live sources it doesn't name follow, by `addedAt` then ID.
public struct SourcesSyncDocument: Codable, Sendable, Equatable {
    public var records: [SourceID: SourceSyncRecord]
    public var tombstones: [SourceID: SyncStamp]
    public var order: LWWRegister<[SourceID]>

    public init(
        records: [SourceID: SourceSyncRecord] = [:], tombstones: [SourceID: SyncStamp] = [:],
        order: LWWRegister<[SourceID]>
    ) {
        self.records = records
        self.tombstones = tombstones
        self.order = order
    }

    /// Every source's projection written at `stamp`.
    public static func seeded(from sources: [Source], stamp: SyncStamp) -> SourcesSyncDocument {
        var records: [SourceID: SourceSyncRecord] = [:]
        var ids: [SourceID] = []
        for source in sources where records[source.id] == nil {
            records[source.id] = SourceSyncProjection.record(from: source, stamp: stamp)
            ids.append(source.id)
        }
        return SourcesSyncDocument(records: records, order: LWWRegister(value: ids, stamp: stamp))
    }

    func isLive(_ record: SourceSyncRecord) -> Bool {
        guard let tomb = tombstones[record.id] else { return true }
        return !(tomb > record.latestStamp)
    }

    /// The local sources this document projects to: order ∩ live, then unordered live by `addedAt`, `id`.
    public var sources: [Source] {
        var result: [Source] = []
        var seen = Set<SourceID>()
        for id in order.value {
            if let record = records[id], isLive(record), seen.insert(id).inserted { result.append(record.source) }
        }
        let rest = records.values.filter { isLive($0) && !seen.contains($0.id) }.sorted {
            $0.addedAt != $1.addedAt ? $0.addedAt < $1.addedAt : $0.id.rawValue.uuidString < $1.id.rawValue.uuidString
        }
        return result + rest.map(\.source)
    }

    /// The document after a local edit `from` → `to`: stamps only the fields whose PROJECTION changed, tombstones
    /// removed sources, and restamps the order only when the relative order (or membership by addition) changed.
    /// The no-op check compares the old local source's projection with the new one's, never the document's
    /// current value: a local edit that leaves the wire form unchanged (a path-only server edit, one email
    /// username for another, one URL-shaped name for another) restamps nothing, even when the document holds a
    /// different value written elsewhere. The engine (Task 6) diffs the local sources against this document to
    /// find what the wire form lost; Task 7 carries the full server URL and username through CloudKit.
    ///
    /// Only a GENUINE addition (a source in `to` but not in `from`) inserts a record. A source present on both
    /// sides that the document lacks (a remote tombstone beat it) is never re-inserted by an edit: the tombstone
    /// stands unless the source is locally re-added. When the old and new local projections are identical the
    /// document is returned unchanged.
    public func recording(from: [Source], to: [Source], stamp: SyncStamp) -> SourcesSyncDocument {
        let project = { (sources: [Source]) in sources.map { SourceSyncProjection.record(from: $0, stamp: stamp) } }
        if project(from) == project(to) { return self }

        var doc = self
        let oldByID = Dictionary(from.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let newIDs = Set(to.map(\.id))

        for source in to {
            let projected = SourceSyncProjection.record(from: source, stamp: stamp)
            guard let old = oldByID[source.id] else {
                // Genuine addition. A source the cloud already holds LIVE that this device only just got: nothing to
                // restamp. Beaten content kept by a merge (hidden by a tombstone) is overwritten by the re-add.
                if let existing = doc.records[source.id] {
                    if !doc.isLive(existing) { doc.records[source.id] = existing.merged(with: projected) }
                } else {
                    doc.records[source.id] = projected
                }
                continue
            }
            // An edit of a source the document no longer holds (tombstoned elsewhere): the tombstone stands.
            guard let existing = doc.records[source.id] else { continue }
            // An edit whose NEW value is unprojectable (no http(s) server on an Xtream source) keeps the document's
            // ENTIRE record byte-identical, on the first such edit and every later one, whatever the old kind (an
            // M3U record or an Xtream record with an endpoint alike): no field of the edit is merged into it, so
            // peers keep the last connection that was safe to publish. Only a record that is ITSELF the
            // unprojectable shape (Xtream with no server: the source never had an endpoint) records as usual.
            let recordIsUnprojectable = existing.kind.value == .xtream && existing.xtreamServer.value == nil
            if SecretPayload.staysLocal(source), !recordIsUnprojectable { continue }
            let before = SourceSyncProjection.record(from: old, stamp: stamp)
            doc.records[source.id] = existing.adopting(
                projected,
                name: before.name.value != projected.name.value,
                kind: before.kind.value != projected.kind.value,
                server: before.xtreamServer.value != projected.xtreamServer.value,
                username: before.xtreamUsername.value != projected.xtreamUsername.value,
                guideOverride: before.hasGuideOverride.value != projected.hasGuideOverride.value,
                enabled: before.isEnabled.value != projected.isEnabled.value)
        }
        for old in from where !newIDs.contains(old.id) {
            guard let record = doc.records[old.id] else { continue }
            // Strictly-newer rule: an equal or older effective tombstone changes nothing (the record stays and
            // no tombstone is written), exactly as a merge would treat it.
            let effective = max(doc.tombstones[old.id] ?? stamp, stamp)
            guard effective > record.latestStamp else { continue }
            doc.records[old.id] = nil
            doc.tombstones[old.id] = effective
        }

        func liveIDs(_ sources: [Source], in document: SourcesSyncDocument) -> [SourceID] {
            var seen = Set<SourceID>()
            return sources.map(\.id).filter { id in
                guard let record = document.records[id], document.isLive(record) else { return false }
                return seen.insert(id).inserted
            }
        }
        // Membership of the old sequence is judged against the PRE-edit document, so a source that only just
        // became projectable counts as an addition and the order is restamped to place it.
        let newOrder = liveIDs(to, in: doc)
        if newOrder != liveIDs(from, in: self).filter({ newIDs.contains($0) }) {
            doc.order = LWWRegister(value: newOrder, stamp: stamp)
        }
        return doc
    }

    /// First join of a device that already has sources to an existing cloud document (`self`). Local sources the
    /// cloud lacks are ADDED (absence is never deletion), except an ID the cloud holds a tombstone for: it was
    /// deleted elsewhere, so it is not re-added here (the next merge reports it as deleted). Cloud records and
    /// the established order are untouched; the order is restamped only when something live was added.
    public func joining(_ local: [Source], stamp: SyncStamp) -> SourcesSyncDocument {
        var doc = self
        var added: [SourceID] = []
        for source in local where doc.records[source.id] == nil && doc.tombstones[source.id] == nil {
            doc.records[source.id] = SourceSyncProjection.record(from: source, stamp: stamp)
            added.append(source.id)
        }
        if !added.isEmpty {
            doc.order = LWWRegister(value: sources.map(\.id) + added, stamp: stamp)
        }
        return doc
    }

    /// Drops tombstones older than `cutoff` together with any record content they beat. A replica older than
    /// the cutoff that still holds the source may resurrect it: the documented retention tradeoff.
    public mutating func pruneTombstones(olderThan cutoff: Date) {
        let limit = Int64((cutoff.timeIntervalSince1970 * 1000).rounded(.down))
        for (id, stamp) in tombstones where stamp.millis < limit {
            tombstones[id] = nil
            if let record = records[id], stamp > record.latestStamp { records[id] = nil }
        }
    }

    // MARK: Canonical coding (arrays sorted by ID; duplicates merge instead of failing)

    private struct WireOut: Encodable {
        var records: [SourceSyncRecord]
        var tombstones: [Tombstone<SourceID>]
        var order: LWWRegister<[SourceID]>
    }

    /// Tolerant element: a record that cannot be decoded, or that the record type refuses (a server that is not
    /// origin-only), is skipped, not fatal. A record that decodes is valid by construction.
    private struct LossyRecord: Decodable {
        var record: SourceSyncRecord?
        init(from decoder: any Decoder) throws { record = try? SourceSyncRecord(from: decoder) }
    }

    private struct WireIn: Decodable {
        var records: [LossyRecord]
        var tombstones: [Tombstone<SourceID>]
        var order: LWWRegister<[SourceID]>
    }

    /// Inbound records the record type refuses are skipped whole; field rules (name, username) apply field-scoped
    /// inside the record's own decoder.
    public init(from decoder: any Decoder) throws {
        let wire = try WireIn(from: decoder)
        self.init(order: wire.order)
        for record in wire.records.compactMap(\.record) {
            records[record.id] = records[record.id].map { $0.merged(with: record) } ?? record
        }
        for tomb in wire.tombstones {
            tombstones[tomb.id] = max(tombstones[tomb.id] ?? tomb.stamp, tomb.stamp)
        }
    }

    public func encode(to encoder: any Encoder) throws {
        let key: (SourceID) -> String = { $0.rawValue.uuidString }
        try WireOut(
            records: records.values.sorted { key($0.id) < key($1.id) },
            tombstones: tombstones.map { Tombstone(id: $0.key, stamp: $0.value) }.sorted { key($0.id) < key($1.id) },
            order: order
        ).encode(to: encoder)
    }
}
