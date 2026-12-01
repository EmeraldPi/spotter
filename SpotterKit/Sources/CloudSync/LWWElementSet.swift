import Foundation

/// A last-writer-wins element set keyed by `Key`.
///
/// Each key keeps its newest insert and its newest tombstone. A remove wins only over a STRICTLY older
/// insert (equal stamps keep the element). Entries a tombstone has beaten are dropped, so the stored form is
/// canonical and merge is commutative, associative and idempotent. Two inserts with an identical stamp but
/// different elements resolve by the greater canonical encoding (`SyncTieBreak`).
public struct LWWElementSet<Key: Codable & Hashable & Sendable, Element: Codable & Sendable & Equatable>:
    Codable, Sendable, Equatable
{
    public struct Entry: Codable, Sendable, Equatable {
        public var key: Key
        public var element: Element
        public var stamp: SyncStamp
    }

    private var entries: [Key: Entry]
    private var removed: [Key: SyncStamp]

    public init() {
        entries = [:]
        removed = [:]
    }

    /// Keys currently present, with their elements.
    public var live: [Key: Element] {
        entries.mapValues(\.element)
    }

    /// Stamps of each live element.
    public func stamp(for key: Key) -> SyncStamp? {
        entries[key]?.stamp
    }

    public var tombstones: [Tombstone<Key>] {
        removed.map { Tombstone(id: $0.key, stamp: $0.value) }
    }

    public mutating func insert(_ element: Element, for key: Key, at stamp: SyncStamp) {
        var element = element
        if let current = entries[key] {
            if current.stamp > stamp { return }
            if current.stamp == stamp { element = SyncTieBreak.resolve(current.element, element) }
        }
        entries[key] = Entry(key: key, element: element, stamp: stamp)
        normalize(key)
    }

    public mutating func remove(_ key: Key, at stamp: SyncStamp) {
        if let current = removed[key], current >= stamp { return }
        removed[key] = stamp
        normalize(key)
    }

    public func merged(with other: LWWElementSet) -> LWWElementSet {
        var result = self
        for entry in other.entries.values {
            result.insert(entry.element, for: entry.key, at: entry.stamp)
        }
        for (key, stamp) in other.removed {
            result.remove(key, at: stamp)
        }
        return result
    }

    /// Drops tombstones whose stamp is older than `cutoff`. A replica older than the cutoff that still holds
    /// the element may resurrect it; that is the documented retention tradeoff.
    public mutating func pruneTombstones(olderThan cutoff: Date) {
        let limit = Int64((cutoff.timeIntervalSince1970 * 1000).rounded(.down))
        removed = removed.filter { $0.value.millis >= limit }
    }

    private mutating func normalize(_ key: Key) {
        if let entry = entries[key], let tomb = removed[key], tomb > entry.stamp {
            entries[key] = nil
        }
    }

    // MARK: Canonical coding (arrays sorted by the key's encoded bytes)

    private struct Wire: Codable {
        var entries: [Entry]
        var tombstones: [Tombstone<Key>]
    }

    public init(from decoder: any Decoder) throws {
        let wire = try Wire(from: decoder)
        self.init()
        for entry in wire.entries { insert(entry.element, for: entry.key, at: entry.stamp) }
        for tomb in wire.tombstones { remove(tomb.id, at: tomb.stamp) }
    }

    public func encode(to encoder: any Encoder) throws {
        let sortedEntries = try entries.values.map { try (Self.sortKey($0.key), $0) }
            .sorted { $0.0.lexicographicallyPrecedes($1.0) }.map(\.1)
        let sortedTombs = try tombstones.map { try (Self.sortKey($0.id), $0) }
            .sorted { $0.0.lexicographicallyPrecedes($1.0) }.map(\.1)
        try Wire(entries: sortedEntries, tombstones: sortedTombs).encode(to: encoder)
    }

    private static func sortKey(_ key: Key) throws -> [UInt8] {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        // Wrap so scalar keys encode under older Foundation fragment rules too.
        return Array(try encoder.encode([key]))
    }
}
