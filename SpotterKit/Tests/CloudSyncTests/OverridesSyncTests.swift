import Foundation
import Testing

@testable import CloudSync
@testable import SpotterModels

struct OverridesSyncTests {
    static let a = StampTests.devA
    static let b = StampTests.devB
    static func st(_ m: Int64, _ c: UInt32 = 0, _ d: DeviceID = a) -> SyncStamp {
        SyncStamp(millis: m, counter: c, device: d)
    }
    static let s1 = SourceID(rawValue: UUID(uuidString: "11111111-1111-1111-1111-111111111111")!)
    static let s2 = SourceID(rawValue: UUID(uuidString: "22222222-2222-2222-2222-222222222222")!)
    static func ch(_ s: SourceID, _ key: String) -> ChannelID { ChannelID(sourceID: s, key: key) }
    static func date(_ seconds: TimeInterval) -> Date { Date(timeIntervalSince1970: seconds) }
    static let live: Set<SourceID> = [s1, s2]
    static let farPast = Date(timeIntervalSince1970: 0)

    static func overrides(pins: [(String, SourceID, ChannelID)] = [], exclusions: [(String, ChannelID, TimeInterval)] = [])
        -> MatchOverrides
    {
        MatchOverrides(
            pins: pins.map { NetworkPin(networkKey: $0.0, sourceID: $0.1, channelID: $0.2) },
            exclusions: exclusions.map { GameExclusion(gameID: $0.0, channelID: $0.1, createdAt: date($0.2)) })
    }

    static func projected(_ doc: OverridesSyncDocument) -> MatchOverrides {
        doc.overrides(liveSources: live, pruneBefore: farPast)
    }

    // MARK: pins

    @Test func pinsOnDifferentNetworksUnion() {
        let x = OverridesSyncDocument.seeded(
            from: Self.overrides(pins: [("espn", Self.s1, Self.ch(Self.s1, "1"))]), stamp: Self.st(1, 0, Self.a))
        let y = OverridesSyncDocument.seeded(
            from: Self.overrides(pins: [("fox", Self.s1, Self.ch(Self.s1, "2"))]), stamp: Self.st(2, 0, Self.b))
        for merged in [x.merged(with: y), y.merged(with: x)] {
            let pins = Self.projected(merged).pins
            #expect(pins.count == 2)
            #expect(Self.projected(merged).pinnedChannel(networkKey: "espn", sourceID: Self.s1) == Self.ch(Self.s1, "1"))
            #expect(Self.projected(merged).pinnedChannel(networkKey: "fox", sourceID: Self.s1) == Self.ch(Self.s1, "2"))
        }
    }

    @Test func samePinKeyNewerChannelWins() {
        let base = Self.overrides(pins: [("espn", Self.s1, Self.ch(Self.s1, "1"))])
        let seed = OverridesSyncDocument.seeded(from: base, stamp: Self.st(1))
        let x = seed.recording(
            from: base, to: Self.overrides(pins: [("espn", Self.s1, Self.ch(Self.s1, "x"))]), stamp: Self.st(5, 0, Self.a))
        let y = seed.recording(
            from: base, to: Self.overrides(pins: [("espn", Self.s1, Self.ch(Self.s1, "y"))]), stamp: Self.st(6, 0, Self.b))
        for merged in [x.merged(with: y), y.merged(with: x)] {
            #expect(Self.projected(merged).pinnedChannel(networkKey: "espn", sourceID: Self.s1) == Self.ch(Self.s1, "y"))
        }
    }

    @Test func newerUnpinRemovesAndOlderUnpinLosesToRepin() {
        let base = Self.overrides(pins: [("espn", Self.s1, Self.ch(Self.s1, "1"))])
        let seed = OverridesSyncDocument.seeded(from: base, stamp: Self.st(1))
        let unpinned = seed.recording(from: base, to: Self.overrides(), stamp: Self.st(5))
        #expect(Self.projected(unpinned).pins.isEmpty)
        // A stale replica still holding the pin at stamp 1 cannot resurrect it.
        let stale = OverridesSyncDocument.seeded(from: base, stamp: Self.st(1, 0, Self.b))
        #expect(Self.projected(unpinned.merged(with: stale)).pins.isEmpty)
        #expect(Self.projected(stale.merged(with: unpinned)).pins.isEmpty)
        // Re-pin after the unpin wins.
        let repinned = unpinned.recording(from: Self.overrides(), to: base, stamp: Self.st(9))
        #expect(Self.projected(repinned).pins == base.pins)
        #expect(Self.projected(repinned.merged(with: unpinned)).pins == base.pins)
        #expect(Self.projected(unpinned.merged(with: repinned)).pins == base.pins)
        // An older unpin loses to a newer pin from another replica.
        let newerPin = OverridesSyncDocument.seeded(from: base, stamp: Self.st(7, 0, Self.b))
        #expect(Self.projected(unpinned.merged(with: newerPin)).pins == base.pins)
    }

    @Test func pinsForTombstonedOrUnknownSourcesAreDroppedFromProjectionButRetained() {
        let base = Self.overrides(pins: [
            ("espn", Self.s1, Self.ch(Self.s1, "1")), ("fox", Self.s2, Self.ch(Self.s2, "2")),
        ])
        let doc = OverridesSyncDocument.seeded(from: base, stamp: Self.st(1))
        // s2 is not a live source (tombstoned or not yet known).
        let projection = doc.overrides(liveSources: [Self.s1], pruneBefore: Self.farPast)
        #expect(projection.pins == [NetworkPin(networkKey: "espn", sourceID: Self.s1, channelID: Self.ch(Self.s1, "1"))])
        // The document still carries it; when the source becomes live again the pin reappears.
        #expect(doc.pins.live.count == 2)
        #expect(Self.projected(doc).pins.count == 2)
        let wire = try? SyncCoding.encode(doc)
        let decoded = try? SyncCoding.decode(OverridesSyncDocument.self, from: wire ?? Data())
        #expect(decoded == doc)
        #expect(decoded?.pins.live.count == 2)
    }

    @Test func duplicatePinsForOneKeyFirstWins() {
        let dup = Self.overrides(pins: [
            ("espn", Self.s1, Self.ch(Self.s1, "first")), ("espn", Self.s1, Self.ch(Self.s1, "second")),
        ])
        let doc = OverridesSyncDocument.seeded(from: dup, stamp: Self.st(1))
        #expect(Self.projected(doc).pins == [dup.pins[0]])
    }

    // MARK: exclusions

    @Test func exclusionsUnionAndKeepEarliestCreatedAt() {
        let c = Self.ch(Self.s1, "1")
        let x = OverridesSyncDocument.seeded(
            from: Self.overrides(exclusions: [("g1", c, 500), ("g2", c, 700)]), stamp: Self.st(1, 0, Self.a))
        let y = OverridesSyncDocument.seeded(
            from: Self.overrides(exclusions: [("g1", c, 300), ("g3", c, 900)]), stamp: Self.st(2, 0, Self.b))
        for merged in [x.merged(with: y), y.merged(with: x)] {
            let ex = Dictionary(
                uniqueKeysWithValues: Self.projected(merged).exclusions.map { ($0.gameID, $0.createdAt) })
            #expect(ex == ["g1": Self.date(300), "g2": Self.date(700), "g3": Self.date(900)])
        }
    }

    @Test func exclusionPruneIsCutoffExclusiveOnProjectionAndDocument() {
        let c = Self.ch(Self.s1, "1")
        let doc = OverridesSyncDocument.seeded(
            from: Self.overrides(exclusions: [("old", c, 99), ("edge", c, 100), ("new", c, 101)]), stamp: Self.st(1))
        let cutoff = Self.date(100)
        let ids = Set(doc.overrides(liveSources: Self.live, pruneBefore: cutoff).exclusions.map(\.gameID))
        #expect(ids == ["edge", "new"])
        // Matches MatchOverrides.pruneExclusions exactly.
        var model = Self.projected(doc)
        model.pruneExclusions(before: cutoff)
        #expect(Set(model.exclusions.map(\.gameID)) == ids)
        #expect(Set(doc.pruningExclusions(before: cutoff).exclusions.keys.map(\.gameID)) == ids)
    }

    @Test func mergeKeepsALiveExclusionAnExpiredReplicaDoesNotHold() {
        let c = Self.ch(Self.s1, "1")
        let pruned = OverridesSyncDocument.seeded(from: Self.overrides(), stamp: Self.st(1, 0, Self.a))
        let holder = OverridesSyncDocument.seeded(
            from: Self.overrides(exclusions: [("g", c, 150)]), stamp: Self.st(1, 0, Self.b))
        let now = Self.date(100 + 7 * 86400)  // cutoff 100
        #expect(OverridesSyncMerge.merge(local: pruned, remote: holder, now: now).exclusions.count == 1)
        // An expired-only holder contributes nothing.
        let expired = OverridesSyncDocument.seeded(
            from: Self.overrides(exclusions: [("g", c, 90)]), stamp: Self.st(1, 0, Self.a))
        #expect(OverridesSyncMerge.merge(local: expired, remote: pruned, now: now).exclusions.isEmpty)
    }

    @Test func exclusionRetentionIsSevenDays() {
        #expect(OverridesSyncDocument.exclusionRetention == 7 * 86400)
    }

    // MARK: recording / joining

    @Test func recordingStampsOnlyWhatChanged() {
        let base = Self.overrides(
            pins: [("espn", Self.s1, Self.ch(Self.s1, "1")), ("fox", Self.s1, Self.ch(Self.s1, "2"))],
            exclusions: [("g1", Self.ch(Self.s1, "1"), 500)])
        let seed = OverridesSyncDocument.seeded(from: base, stamp: Self.st(1))
        var edited = base
        edited.pin(Self.ch(Self.s1, "9"), sourceID: Self.s1, networkKey: "espn")
        let doc = seed.recording(from: base, to: edited, stamp: Self.st(9))
        let espn = PinKey.make("espn", Self.s1)
        let fox = PinKey.make("fox", Self.s1)
        #expect(doc.pins.stamp(for: espn) == Self.st(9))
        #expect(doc.pins.stamp(for: fox) == Self.st(1))
        #expect(seed.recording(from: base, to: base, stamp: Self.st(9)) == seed)
    }

    @Test func recordingComparesOldAgainstNewNotAgainstTheDocument() {
        // The document holds a remote-written channel; a local edit of ANOTHER pin must not restamp it.
        let base = Self.overrides(pins: [("espn", Self.s1, Self.ch(Self.s1, "1"))])
        var doc = OverridesSyncDocument.seeded(from: base, stamp: Self.st(1))
        let remote = OverridesSyncDocument.seeded(
            from: Self.overrides(pins: [("espn", Self.s1, Self.ch(Self.s1, "remote"))]), stamp: Self.st(5, 0, Self.b))
        doc = doc.merged(with: remote)
        var edited = base
        edited.pin(Self.ch(Self.s1, "2"), sourceID: Self.s1, networkKey: "fox")
        let recorded = doc.recording(from: base, to: edited, stamp: Self.st(9))
        #expect(recorded.pins.stamp(for: PinKey.make("espn", Self.s1)) == Self.st(5, 0, Self.b))
        #expect(recorded.pins.live[PinKey.make("espn", Self.s1)] == Self.ch(Self.s1, "remote"))
        #expect(recorded.pins.stamp(for: PinKey.make("fox", Self.s1)) == Self.st(9))
    }

    @Test func recordingDoesNotRestampAnEqualRemoteValue() {
        let c = Self.ch(Self.s1, "1")
        let base = Self.overrides()
        let doc = OverridesSyncDocument.seeded(
            from: Self.overrides(pins: [("espn", Self.s1, c)]), stamp: Self.st(5, 0, Self.b))
        let recorded = doc.recording(
            from: base, to: Self.overrides(pins: [("espn", Self.s1, c)]), stamp: Self.st(9))
        #expect(recorded == doc)
    }

    @Test func recordingAddsExclusionsOnlyForNewOnesAndNeverRemovesThem() {
        let c = Self.ch(Self.s1, "1")
        let base = Self.overrides(exclusions: [("g1", c, 500)])
        let seed = OverridesSyncDocument.seeded(from: base, stamp: Self.st(1))
        var edited = base
        edited.exclude(c, gameID: "g2", now: Self.date(600))
        let added = seed.recording(from: base, to: edited, stamp: Self.st(2))
        #expect(Set(added.exclusions.keys.map(\.gameID)) == ["g1", "g2"])
        // A local prune (exclusion absent from `to`) never deletes remotely: no tombstones.
        let pruned = added.recording(from: edited, to: Self.overrides(), stamp: Self.st(3))
        #expect(pruned == added)
    }

    @Test func joiningUnionsAndLeavesEstablishedCloudValues() {
        let cloud = OverridesSyncDocument.seeded(
            from: Self.overrides(
                pins: [("espn", Self.s1, Self.ch(Self.s1, "cloud"))], exclusions: [("g1", Self.ch(Self.s1, "1"), 500)]),
            stamp: Self.st(5, 0, Self.b))
        let local = Self.overrides(
            pins: [("espn", Self.s1, Self.ch(Self.s1, "local")), ("fox", Self.s1, Self.ch(Self.s1, "f"))],
            exclusions: [("g1", Self.ch(Self.s1, "1"), 400), ("g2", Self.ch(Self.s1, "1"), 600)])
        let joined = cloud.joining(local, stamp: Self.st(20))
        let p = Self.projected(joined)
        #expect(p.pinnedChannel(networkKey: "espn", sourceID: Self.s1) == Self.ch(Self.s1, "cloud"))
        #expect(p.pinnedChannel(networkKey: "fox", sourceID: Self.s1) == Self.ch(Self.s1, "f"))
        #expect(joined.pins.stamp(for: PinKey.make("espn", Self.s1)) == Self.st(5, 0, Self.b))
        let ex = Dictionary(uniqueKeysWithValues: p.exclusions.map { ($0.gameID, $0.createdAt) })
        #expect(ex == ["g1": Self.date(400), "g2": Self.date(600)])
    }

    @Test func joiningDoesNotReviveAPinTheCloudTombstoned() {
        let c = Self.ch(Self.s1, "1")
        let pinned = Self.overrides(pins: [("espn", Self.s1, c)])
        var cloud = OverridesSyncDocument.seeded(from: pinned, stamp: Self.st(1, 0, Self.b))
        cloud = cloud.recording(from: pinned, to: Self.overrides(), stamp: Self.st(5, 0, Self.b))
        let joined = cloud.joining(pinned, stamp: Self.st(20))
        #expect(joined == cloud)
        #expect(Self.projected(joined).pins.isEmpty)
    }

    @Test func joiningTouchesNothingWhenLocalIsASubset() {
        let local = Self.overrides(pins: [("espn", Self.s1, Self.ch(Self.s1, "1"))], exclusions: [("g", Self.ch(Self.s1, "1"), 500)])
        let cloud = OverridesSyncDocument.seeded(from: local, stamp: Self.st(5, 0, Self.b))
        #expect(cloud.joining(local, stamp: Self.st(20)) == cloud)
        #expect(cloud.joining(Self.overrides(), stamp: Self.st(20)) == cloud)
    }

    // MARK: validation (type level)

    @Test func identifierKeysRejectHostileAndEmptyValues() {
        #expect(throws: OverridesSyncError.self) { try PinKey(networkKey: "", sourceID: Self.s1) }
        #expect(throws: OverridesSyncError.self) {
            try PinKey(networkKey: "http://u:p@host:8080/get.php?password=x", sourceID: Self.s1)
        }
        #expect(throws: OverridesSyncError.self) { try PinKey(networkKey: String(repeating: "x", count: 600), sourceID: Self.s1) }
        #expect(throws: OverridesSyncError.self) { try ExclusionKey(gameID: "", channelID: Self.ch(Self.s1, "1")) }
        #expect(throws: OverridesSyncError.self) { try ExclusionKey(gameID: "g", channelID: Self.ch(Self.s1, "http://x/y?token=1")) }
        #expect(throws: OverridesSyncError.self) { try ExclusionKey(gameID: "https://x", channelID: Self.ch(Self.s1, "1")) }
        #expect((try? PinKey(networkKey: "name:espn+", sourceID: Self.s1)) != nil)
        #expect((try? ExclusionKey(gameID: "4019~12", channelID: Self.ch(Self.s1, "tvg|slug#2"))) != nil)
        // Decoding goes through the same validation.
        let bad = #"{"networkKey":"http://h/x","sourceID":"11111111-1111-1111-1111-111111111111"}"#
        #expect(throws: (any Error).self) { try JSONDecoder().decode(PinKey.self, from: Data(bad.utf8)) }
        let badEx = #"{"gameID":"","channelID":"x"}"#
        #expect(throws: (any Error).self) { try JSONDecoder().decode(ExclusionKey.self, from: Data(badEx.utf8)) }
    }

    @Test func hostileLocalOverridesNeverEnterTheDocument() throws {
        let hostile = "http://u:p@host:8080/live/user/pass/1.ts?token=SECRET"
        let local = Self.overrides(
            pins: [
                ("espn", Self.s1, Self.ch(Self.s1, hostile)),  // URL-shaped channel
                ("http://evil/x?password=y", Self.s1, Self.ch(Self.s1, "1")),  // URL-shaped network key
                ("fox", Self.s1, Self.ch(Self.s1, "ok")),
            ],
            exclusions: [
                (hostile, Self.ch(Self.s1, "1"), 500), ("g", Self.ch(Self.s1, hostile), 500),
                ("g-ok", Self.ch(Self.s1, "1"), 500),
            ])
        let doc = OverridesSyncDocument.seeded(from: local, stamp: Self.st(1))
        #expect(doc.pins.live.count == 1)
        #expect(doc.exclusions.count == 1)
        let text = String(decoding: try SyncCoding.encode(doc), as: UTF8.self)
        for needle in ["SECRET", "http", "password", "token", "evil", "u:p"] {
            #expect(!text.contains(needle))
        }
        // The other entry paths are guarded the same way.
        let recorded = OverridesSyncDocument.seeded(from: Self.overrides(), stamp: Self.st(1))
            .recording(from: Self.overrides(), to: local, stamp: Self.st(2))
        #expect(recorded == OverridesSyncDocument.seeded(from: Self.overrides(), stamp: Self.st(1))
            .recording(from: Self.overrides(), to: Self.overrides(
                pins: [("fox", Self.s1, Self.ch(Self.s1, "ok"))], exclusions: [("g-ok", Self.ch(Self.s1, "1"), 500)]),
                stamp: Self.st(2)))
        let joined = OverridesSyncDocument.seeded(from: Self.overrides(), stamp: Self.st(1)).joining(local, stamp: Self.st(2))
        #expect(joined.pins.live.count == 1)
        #expect(joined.exclusions.count == 1)
    }

    @Test func decodingSkipsOnlyTheHostileItems() throws {
        let good = OverridesSyncDocument.seeded(
            from: Self.overrides(
                pins: [("fox", Self.s1, Self.ch(Self.s1, "ok"))], exclusions: [("g-ok", Self.ch(Self.s1, "1"), 500)]),
            stamp: Self.st(1))
        var json = try #require(try JSONSerialization.jsonObject(with: SyncCoding.encode(good)) as? [String: Any])
        var pins = try #require(json["pins"] as? [String: Any])
        var entries = try #require(pins["entries"] as? [[String: Any]])
        var tombs = [[String: Any]]()
        let stamp = try #require(entries.first?["stamp"])
        entries.append([  // hostile network key
            "key": ["networkKey": "http://h/x?token=1", "sourceID": Self.s1.rawValue.uuidString],
            "element": "\(Self.s1.rawValue.uuidString)/1", "stamp": stamp,
        ])
        entries.append([  // hostile channel element
            "key": ["networkKey": "espn", "sourceID": Self.s1.rawValue.uuidString],
            "element": "http://h/x?token=1", "stamp": stamp,
        ])
        entries.append(["garbage": 1])
        tombs.append(["id": ["networkKey": "", "sourceID": Self.s1.rawValue.uuidString], "stamp": stamp])
        pins["entries"] = entries
        pins["tombstones"] = tombs
        json["pins"] = pins
        var exclusions = try #require(json["exclusions"] as? [[String: Any]])
        exclusions.append(["gameID": "g", "channelID": "http://h/x", "createdAt": "2026-01-01T00:00:00.000Z"])
        exclusions.append(["gameID": "", "channelID": "x", "createdAt": "2026-01-01T00:00:00.000Z"])
        exclusions.append(["nope": true])
        json["exclusions"] = exclusions
        let decoded = try SyncCoding.decode(
            OverridesSyncDocument.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(decoded == good)
    }

    @Test func decodingDuplicateExclusionsKeepsTheEarliest() throws {
        let c = Self.ch(Self.s1, "1")
        let doc = OverridesSyncDocument.seeded(from: Self.overrides(exclusions: [("g", c, 500)]), stamp: Self.st(1))
        var json = try #require(try JSONSerialization.jsonObject(with: SyncCoding.encode(doc)) as? [String: Any])
        var exclusions = try #require(json["exclusions"] as? [[String: Any]])
        var later = exclusions[0]
        later["createdAt"] = "2030-01-01T00:00:00.000Z"
        var earlier = exclusions[0]
        earlier["createdAt"] = "1970-01-01T00:00:00.100Z"
        exclusions = [later, earlier]
        json["exclusions"] = exclusions
        let decoded = try SyncCoding.decode(
            OverridesSyncDocument.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(decoded.exclusions[try ExclusionKey(gameID: "g", channelID: c)] == Date(timeIntervalSince1970: 0.1))
    }

    // MARK: wire

    static let allowedKeys: Set<String> = [
        "pins", "exclusions", "entries", "tombstones", "key", "element", "stamp", "id", "networkKey", "sourceID",
        "gameID", "channelID", "createdAt", "millis", "counter", "device",
    ]

    static func objectKeys(_ any: Any) -> Set<String> {
        if let dict = any as? [String: Any] {
            return Set(dict.keys).union(dict.values.flatMap { objectKeys($0) })
        }
        if let array = any as? [Any] { return Set(array.flatMap { objectKeys($0) }) }
        return []
    }

    @Test func encodedBytesContainNoKeyOutsideTheAllowlistAndRoundTrip() throws {
        let base = Self.overrides(
            pins: [("espn", Self.s1, Self.ch(Self.s1, "1")), ("fox", Self.s2, Self.ch(Self.s2, "2"))],
            exclusions: [("g1", Self.ch(Self.s1, "1"), 500), ("g2", Self.ch(Self.s2, "9"), 700)])
        var doc = OverridesSyncDocument.seeded(from: base, stamp: Self.st(1))
        var edited = base
        edited.unpin(networkKey: "fox", sourceID: Self.s2)
        doc = doc.recording(from: base, to: edited, stamp: Self.st(2))  // a pin tombstone
        let data = try SyncCoding.encode(doc)
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(Set(object.keys) == ["pins", "exclusions"])
        let pins = try #require(object["pins"] as? [String: Any])
        #expect(Set(pins.keys) == ["entries", "tombstones"])
        #expect(try #require(pins["entries"] as? [Any]).count == 1)
        #expect(try #require(pins["tombstones"] as? [Any]).count == 1)
        let keys = Self.objectKeys(object)
        #expect(keys.subtracting(Self.allowedKeys).isEmpty)
        #expect(keys.isSuperset(of: ["networkKey", "sourceID", "gameID", "channelID", "createdAt"]))
        #expect(!String(decoding: data, as: UTF8.self).contains("http"))
        let decoded = try SyncCoding.decode(OverridesSyncDocument.self, from: data)
        #expect(decoded == doc)
        #expect(try SyncCoding.encode(decoded) == data)
    }

    @Test func encodingIsByteStableAcrossInsertionOrder() throws {
        let c = Self.ch(Self.s1, "1")
        let one = Self.overrides(exclusions: [("a", c, 1), ("b", c, 2), ("c", c, 3)])
        let two = Self.overrides(exclusions: [("c", c, 3), ("a", c, 1), ("b", c, 2)])
        #expect(
            try SyncCoding.encode(OverridesSyncDocument.seeded(from: one, stamp: Self.st(1)))
                == SyncCoding.encode(OverridesSyncDocument.seeded(from: two, stamp: Self.st(1))))
    }

    @Test func pinTombstonesPruneAt90Days() {
        let pinned = Self.overrides(pins: [("espn", Self.s1, Self.ch(Self.s1, "1"))])
        var doc = OverridesSyncDocument.seeded(from: pinned, stamp: Self.st(1))
        doc = doc.recording(from: pinned, to: Self.overrides(), stamp: Self.st(2_000))
        #expect(doc.pins.tombstones.count == 1)
        var kept = doc
        kept.pruneTombstones(olderThan: Date(timeIntervalSince1970: 1.0))
        #expect(kept.pins.tombstones.count == 1)
        var gone = doc
        gone.pruneTombstones(olderThan: Date(timeIntervalSince1970: 3.0))
        #expect(gone.pins.tombstones.isEmpty)
    }

    // MARK: merge laws

    @Test func mergeIsCommutativeAssociativeIdempotent() {
        let base = Self.overrides(
            pins: [("espn", Self.s1, Self.ch(Self.s1, "1")), ("fox", Self.s2, Self.ch(Self.s2, "2"))],
            exclusions: [("g1", Self.ch(Self.s1, "1"), 500)])
        let seed = OverridesSyncDocument.seeded(from: base, stamp: Self.st(1))
        let x = seed.recording(
            from: base,
            to: Self.overrides(
                pins: [("espn", Self.s1, Self.ch(Self.s1, "x"))],
                exclusions: [("g1", Self.ch(Self.s1, "1"), 500), ("g2", Self.ch(Self.s1, "1"), 800)]),
            stamp: Self.st(5, 0, Self.a))
        let y = seed.recording(
            from: base,
            to: Self.overrides(
                pins: [("espn", Self.s1, Self.ch(Self.s1, "y")), ("fox", Self.s2, Self.ch(Self.s2, "2")),
                       ("nbc", Self.s1, Self.ch(Self.s1, "n"))],
                exclusions: [("g1", Self.ch(Self.s1, "1"), 500), ("g2", Self.ch(Self.s1, "1"), 700)]),
            stamp: Self.st(6, 0, Self.b))
        let z = seed.recording(from: base, to: Self.overrides(), stamp: Self.st(7, 0, Self.a))
        let docs = [x, y, z]
        for p in docs {
            #expect(p.merged(with: p) == p)
            for q in docs {
                #expect(p.merged(with: q) == q.merged(with: p))
                for r in docs {
                    #expect(p.merged(with: q).merged(with: r) == p.merged(with: q.merged(with: r)))
                }
            }
        }
    }

    @Test func mergeAtAFixedNowIsCommutativeAndEarliestLiveDateWins() {
        let c = Self.ch(Self.s1, "1")
        let x = OverridesSyncDocument.seeded(from: Self.overrides(exclusions: [("g", c, 90)]), stamp: Self.st(1))
        let y = OverridesSyncDocument.seeded(from: Self.overrides(exclusions: [("g", c, 150)]), stamp: Self.st(1, 0, Self.b))
        let now = Self.date(100 + 7 * 86400)  // cutoff 100
        let one = OverridesSyncMerge.merge(local: x, remote: y, now: now)
        let two = OverridesSyncMerge.merge(local: y, remote: x, now: now)
        #expect(one == two)
        #expect(Self.projected(one).exclusions.map(\.createdAt) == [Self.date(150)])  // 90 expired, 150 live
    }

    @Test func replayingAnInputDoesNotChangeTheMergedResult() {
        let c = Self.ch(Self.s1, "1")
        let x = OverridesSyncDocument.seeded(from: Self.overrides(exclusions: [("g", c, 90)]), stamp: Self.st(1))
        let y = OverridesSyncDocument.seeded(from: Self.overrides(exclusions: [("g", c, 150)]), stamp: Self.st(1, 0, Self.b))
        let now = Self.date(100 + 7 * 86400)
        let once = OverridesSyncMerge.merge(local: x, remote: y, now: now)
        // Replaying either input (an at-least-once redelivery) must not add or remove anything.
        #expect(OverridesSyncMerge.merge(local: once, remote: y, now: now) == once)
        #expect(OverridesSyncMerge.merge(local: once, remote: x, now: now) == once)
        #expect(OverridesSyncMerge.merge(local: once, remote: once, now: now) == once)
        #expect(once.exclusions.count == 1)
    }

    @Test func groupingDoesNotChangeTheMergedResult() {
        let c = Self.ch(Self.s1, "1")
        func doc(_ t: TimeInterval, _ d: DeviceID) -> OverridesSyncDocument {
            OverridesSyncDocument.seeded(from: Self.overrides(exclusions: [("g", c, t)]), stamp: Self.st(1, 0, d))
        }
        let x = doc(90, Self.a), y = doc(150, Self.b), z = doc(160, Self.a)
        let now = Self.date(100 + 7 * 86400)
        func m(_ l: OverridesSyncDocument, _ r: OverridesSyncDocument) -> OverridesSyncDocument {
            OverridesSyncMerge.merge(local: l, remote: r, now: now)
        }
        let left = m(m(x, y), z)
        let right = m(x, m(y, z))
        let other = m(m(y, z), x)
        #expect(left == right)
        #expect(left == other)
        #expect(Self.projected(left).exclusions.map(\.createdAt) == [Self.date(150)])
    }

    // MARK: millisecond boundary

    @Test func exactCutoffBoundaryAtWholeAndFractionalMilliseconds() {
        let c = Self.ch(Self.s1, "1")
        for cutoff in [100.0, 100.0004, 100.0006, 99.9996, 100.123] {
            let at = OverridesSyncDocument.seeded(
                from: Self.overrides(exclusions: [("at", c, cutoff)]), stamp: Self.st(1))
            let cut = Self.date(cutoff)
            // createdAt == cutoff is KEPT (cutoff exclusive), in the projection and in the document.
            #expect(at.overrides(liveSources: Self.live, pruneBefore: cut).exclusions.count == 1, "cutoff \(cutoff)")
            #expect(at.pruningExclusions(before: cut).exclusions.count == 1, "cutoff \(cutoff)")
            // One whole millisecond-plus below the cutoff is dropped, and one above is kept.
            let below = OverridesSyncDocument.seeded(
                from: Self.overrides(exclusions: [("b", c, cutoff - 0.002)]), stamp: Self.st(1))
            #expect(below.overrides(liveSources: Self.live, pruneBefore: cut).exclusions.isEmpty, "cutoff \(cutoff)")
            #expect(below.pruningExclusions(before: cut).exclusions.isEmpty, "cutoff \(cutoff)")
            let above = OverridesSyncDocument.seeded(
                from: Self.overrides(exclusions: [("a", c, cutoff + 0.002)]), stamp: Self.st(1))
            #expect(above.overrides(liveSources: Self.live, pruneBefore: cut).exclusions.count == 1, "cutoff \(cutoff)")
        }
    }

    @Test func fractionalCutoffMatchesLocalPruneAtWholeMillisecondPrecision() {
        let c = Self.ch(Self.s1, "1")
        for cutoff in [100.0, 100.0004, 100.123] {
            let created = Self.date(cutoff)
            let doc = OverridesSyncDocument.seeded(from: Self.overrides(exclusions: [("x", c, cutoff)]), stamp: Self.st(1))
            var local = Self.overrides(exclusions: [("x", c, cutoff)])
            local.pruneExclusions(before: created)  // local rule keeps createdAt == cutoff
            #expect(local.exclusions.count == 1)
            #expect(doc.overrides(liveSources: Self.live, pruneBefore: created).exclusions.count == local.exclusions.count)
        }
    }

    // MARK: unpin always stamps

    @Test func unpinOfAKeyNeverHeldLiveStillBeatsAnOlderPeerPin() {
        let c = Self.ch(Self.s1, "1")
        let pinned = Self.overrides(pins: [("espn", Self.s1, c)])
        // This replica never saw the pin (empty document), but the local model had it, and the user unpins at 9.
        let empty = OverridesSyncDocument()
        let unpinned = empty.recording(from: pinned, to: Self.overrides(), stamp: Self.st(9))
        #expect(unpinned.pins.tombstones.count == 1)
        let peer = OverridesSyncDocument.seeded(from: pinned, stamp: Self.st(7, 0, Self.b))
        #expect(Self.projected(unpinned.merged(with: peer)).pins.isEmpty)
        #expect(Self.projected(peer.merged(with: unpinned)).pins.isEmpty)
        // A newer re-pin still wins.
        let newer = OverridesSyncDocument.seeded(from: pinned, stamp: Self.st(11, 0, Self.b))
        #expect(Self.projected(unpinned.merged(with: newer)).pins == pinned.pins)
    }
}

extension PinKey {
    static func make(_ network: String, _ source: SourceID) -> PinKey {
        try! PinKey(networkKey: network, sourceID: source)
    }
}
