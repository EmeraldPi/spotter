import Foundation
import SpotterModels

/// The `spotter.v1.overrides` body: pins as a last-writer-wins element set and exclusions as a grow-only map.
///
/// - Pins are keyed by `PinKey` (network + source); the element is the pinned channel. A newer channel wins, a
///   newer unpin removes, a re-pin after an unpin wins (element-set semantics).
/// - Exclusions are keyed by `ExclusionKey` and carry `createdAt`; replicas union them and keep the EARLIEST
///   `createdAt`. There are no tombstones: an exclusion only ever leaves by aging out of the 7-day window, which
///   every replica applies to BOTH merge inputs before joining (cutoff exclusive, exactly like
///   `MatchOverrides.pruneExclusions`).
/// - Pins for sources that are not live are dropped from the projection but stay in the document, so a source
///   that arrives later (or is re-added) gets its pins back; they leave only through pin-tombstone pruning. When
///   liveness is unknown (the Sources domain is newer-schema/unmergeable) the projection passes `nil` and keeps
///   every pin verbatim.
///
/// Every key and element is validated by its type or at the boundary that builds the document; decoding skips
/// invalid items one by one, so a damaged payload never loses its valid siblings.
public struct OverridesSyncDocument: Codable, Sendable, Equatable {
    /// Exclusions older than this (relative to `now`) are dropped, matching the local store's rule.
    public static let exclusionRetention: TimeInterval = 7 * 86400

    public internal(set) var pins: LWWElementSet<PinKey, ChannelID>
    public internal(set) var exclusions: [ExclusionKey: Date]

    public init() {
        pins = LWWElementSet()
        exclusions = [:]
    }

    init(pins: LWWElementSet<PinKey, ChannelID>, exclusions: [ExclusionKey: Date]) {
        self.pins = pins
        self.exclusions = exclusions
    }

    // MARK: building from local overrides

    /// Every valid local override written at `stamp`. Invalid identifiers (empty, over-long, URL-shaped) never
    /// enter the document.
    public static func seeded(from overrides: MatchOverrides, stamp: SyncStamp) -> OverridesSyncDocument {
        var doc = OverridesSyncDocument()
        for (key, channel) in pinMap(overrides.pins) { doc.pins.insert(channel, for: key, at: stamp) }
        for (key, date) in exclusionMap(overrides.exclusions) { doc.addExclusion(key, date) }
        return doc
    }

    /// The document after a local edit `from` → `to`: only what the EDIT changed is written. A pin whose
    /// old-local and new-local values differ is inserted (unless the document already shows that channel), a
    /// pin removed locally is ALWAYS tombstoned (whether or not the document holds it live), and exclusions new to the local
    /// set are added. A local prune (an exclusion that left `to`) writes nothing: exclusions have no tombstones.
    public func recording(from: MatchOverrides, to: MatchOverrides, stamp: SyncStamp) -> OverridesSyncDocument {
        var doc = self
        let oldPins = Self.pinMap(from.pins)
        let newPins = Self.pinMap(to.pins)
        for (key, channel) in newPins where oldPins[key] != channel {
            if doc.pins.live[key] != channel { doc.pins.insert(channel, for: key, at: stamp) }
        }
        for key in oldPins.keys where newPins[key] == nil {
            // Always recorded, whether or not this replica holds the pin live: the tombstone must beat an
            // older peer pin this replica has not seen yet.
            doc.pins.remove(key, at: stamp)
        }
        let oldExclusions = Self.exclusionMap(from.exclusions)
        for (key, date) in Self.exclusionMap(to.exclusions) where oldExclusions[key] == nil {
            doc.addExclusion(key, date)
        }
        return doc
    }

    /// First join of a device with local overrides to an existing cloud document (`self`): exclusions are
    /// unioned (earliest kept); a local pin is added only when the cloud has no entry for its key at all, so
    /// the cloud's established pin wins and a pin another device unpinned is not revived. Returns the document
    /// unchanged when the local side adds nothing.
    public func joining(_ local: MatchOverrides, stamp: SyncStamp) -> OverridesSyncDocument {
        var doc = self
        let tombstoned = Set(pins.tombstones.map(\.id))
        for (key, channel) in Self.pinMap(local.pins) where doc.pins.live[key] == nil && !tombstoned.contains(key) {
            doc.pins.insert(channel, for: key, at: stamp)
        }
        for (key, date) in Self.exclusionMap(local.exclusions) { doc.addExclusion(key, date) }
        return doc
    }

    // MARK: projection and pruning

    /// The local `MatchOverrides` this document projects to, in deterministic order. Pins whose source is not in
    /// `liveSources` are left out (they stay in the document); `nil` means no liveness filtering at all (the
    /// Sources domain is newer-schema/unmergeable, so nothing is known about liveness and every pin is kept
    /// verbatim). Exclusions older than `pruneBefore` are left out (cutoff exclusive: `createdAt == pruneBefore`
    /// is kept).
    public func overrides(liveSources: Set<SourceID>?, pruneBefore cutoff: Date) -> MatchOverrides {
        let pinList = pins.live
            .filter { liveSources?.contains($0.key.sourceID) ?? true }
            .sorted {
                ($0.key.networkKey, $0.key.sourceID.rawValue.uuidString)
                    < ($1.key.networkKey, $1.key.sourceID.rawValue.uuidString)
            }
            .map { NetworkPin(networkKey: $0.key.networkKey, sourceID: $0.key.sourceID, channelID: $0.value) }
        let exclusionList = exclusions
            .filter { Self.isRetained($0.value, cutoff: cutoff) }
            .sorted {
                ($0.value, $0.key.gameID, $0.key.channelID.rawValue) < ($1.value, $1.key.gameID, $1.key.channelID.rawValue)
            }
            .map { GameExclusion(gameID: $0.key.gameID, channelID: $0.key.channelID, createdAt: $0.value) }
        return MatchOverrides(pins: pinList, exclusions: exclusionList)
    }

    /// The document without exclusions older than `cutoff` (cutoff exclusive).
    public func pruningExclusions(before cutoff: Date) -> OverridesSyncDocument {
        var doc = self
        doc.exclusions = exclusions.filter { Self.isRetained($0.value, cutoff: cutoff) }
        return doc
    }

    /// The pruning rule, at WHOLE-MILLISECOND precision (the wire's precision): an exclusion is kept iff its
    /// `createdAt` is not before the cutoff (cutoff exclusive, like `MatchOverrides.pruneExclusions`), with both
    /// sides rounded to the millisecond. Rounding the cutoff too means an exclusion created exactly at a
    /// fractional cutoff is kept, never dropped by the rounding of its own date. The only difference from the
    /// local rule is sub-millisecond: a date less than one millisecond below the cutoff is kept when both round to
    /// the same millisecond. (Across devices the 7-day boundary is only as exact as their clocks, D6.)
    static func isRetained(_ createdAt: Date, cutoff: Date) -> Bool {
        canonical(createdAt) >= canonical(cutoff)
    }

    /// Drops pin tombstones older than `cutoff` (the shared 90-day retention tradeoff).
    public mutating func pruneTombstones(olderThan cutoff: Date) {
        pins.pruneTombstones(olderThan: cutoff)
    }

    // MARK: helpers

    /// Valid local pins keyed by identity, first one wins (as `MatchOverrides.pinnedChannel` reads them).
    static func pinMap(_ pins: [NetworkPin]) -> [PinKey: ChannelID] {
        var map: [PinKey: ChannelID] = [:]
        for pin in pins {
            guard OverridesSyncError.isValid(identifier: pin.channelID.rawValue),
                let key = try? PinKey(networkKey: pin.networkKey, sourceID: pin.sourceID),
                map[key] == nil
            else { continue }
            map[key] = pin.channelID
        }
        return map
    }

    /// Valid local exclusions keyed by identity with the earliest `createdAt`.
    static func exclusionMap(_ exclusions: [GameExclusion]) -> [ExclusionKey: Date] {
        var map: [ExclusionKey: Date] = [:]
        for exclusion in exclusions {
            guard let key = try? ExclusionKey(gameID: exclusion.gameID, channelID: exclusion.channelID) else { continue }
            let date = Self.canonical(exclusion.createdAt)
            map[key] = min(map[key] ?? date, date)
        }
        return map
    }

    mutating func addExclusion(_ key: ExclusionKey, _ date: Date) {
        let date = Self.canonical(date)
        exclusions[key] = min(exclusions[key] ?? date, date)
    }

    /// Whole milliseconds, so a date survives the wire round trip unchanged.
    static func canonical(_ date: Date) -> Date {
        Date(timeIntervalSince1970: (date.timeIntervalSince1970 * 1000).rounded() / 1000)
    }

    // MARK: Canonical coding (sorted; invalid items skipped one by one)

    private enum CodingKeys: String, CodingKey { case pins, exclusions }

    private struct ExclusionItem: Codable {
        var key: ExclusionKey
        var createdAt: Date

        private enum CodingKeys: String, CodingKey { case gameID, channelID, createdAt }

        init(key: ExclusionKey, createdAt: Date) {
            self.key = key
            self.createdAt = createdAt
        }

        init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            key = try ExclusionKey(
                gameID: try c.decode(String.self, forKey: .gameID),
                channelID: try c.decode(ChannelID.self, forKey: .channelID))
            createdAt = try c.decode(Date.self, forKey: .createdAt)
        }

        func encode(to encoder: any Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(key.gameID, forKey: .gameID)
            try c.encode(key.channelID, forKey: .channelID)
            try c.encode(createdAt, forKey: .createdAt)
        }
    }

    /// Tolerant element: anything that cannot be decoded, or that its type refuses, becomes `nil`.
    private struct Lossy<Value: Decodable>: Decodable {
        var value: Value?
        init(from decoder: any Decoder) { value = try? Value(from: decoder) }
    }

    private struct PinsWire: Decodable {
        var entries: [Lossy<LWWElementSet<PinKey, ChannelID>.Entry>]
        var tombstones: [Lossy<Tombstone<PinKey>>]
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        let wire = try c.decode(PinsWire.self, forKey: .pins)
        for entry in wire.entries.compactMap(\.value)
        where OverridesSyncError.isValid(identifier: entry.element.rawValue) {
            pins.insert(entry.element, for: entry.key, at: entry.stamp)
        }
        for tomb in wire.tombstones.compactMap(\.value) { pins.remove(tomb.id, at: tomb.stamp) }
        for item in try c.decode([Lossy<ExclusionItem>].self, forKey: .exclusions).compactMap(\.value) {
            addExclusion(item.key, item.createdAt)
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(pins, forKey: .pins)
        let items = exclusions
            .map { ExclusionItem(key: $0.key, createdAt: $0.value) }
            .sorted { ($0.key.gameID, $0.key.channelID.rawValue) < ($1.key.gameID, $1.key.channelID.rawValue) }
        try c.encode(items, forKey: .exclusions)
    }
}
