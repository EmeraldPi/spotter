import Foundation
import Testing

@testable import CloudSync
@testable import SpotterModels

struct SourcesSyncTests {
    static let a = StampTests.devA
    static let b = StampTests.devB
    static func st(_ m: Int64, _ c: UInt32 = 0, _ d: DeviceID = a) -> SyncStamp {
        SyncStamp(millis: m, counter: c, device: d)
    }
    static let now = Date(timeIntervalSince1970: 1_800_000_000)

    static func src(
        _ name: String, id: SourceID = .new(), server: String? = nil, username: String? = nil,
        kind: SourceKind = .m3u, enabled: Bool = true, added: TimeInterval = 1_700_000_000
    ) -> Source {
        Source(
            id: id, name: name, kind: kind, xtreamServer: server.flatMap(URL.init(string:)), xtreamUsername: username,
            isEnabled: enabled, addedAt: Date(timeIntervalSince1970: added))
    }
    static func names(_ doc: SourcesSyncDocument) -> [String] { doc.sources.map(\.name) }
    static func doc(_ sources: [Source], _ stamp: SyncStamp) -> SourcesSyncDocument {
        .seeded(from: sources, stamp: stamp)
    }

    // MARK: first join / purge

    @Test func firstJoinUnionsWithNoConflicts() {
        let s1 = Self.src("A"), s2 = Self.src("B")
        let local = Self.doc([s1], Self.st(1, 0, Self.a)), remote = Self.doc([s2], Self.st(2, 0, Self.b))
        let result = SourcesSyncMerge.merge(local: local, remote: remote, base: nil, now: Self.now)
        #expect(Set(result.merged.sources.map(\.id)) == [s1.id, s2.id])
        #expect(result.effects.added == [s2.id])
        #expect(result.effects.deleted.isEmpty)
        #expect(result.conflicts.isEmpty)
    }

    @Test func emptyLocalPurgePlusRemoteAddsAllAndDeletesNothing() {
        let s1 = Self.src("A"), s2 = Self.src("B")
        let empty = SourcesSyncDocument(order: LWWRegister(value: [], stamp: Self.st(0, 0, Self.a)))
        let remote = Self.doc([s1, s2], Self.st(5, 0, Self.b))
        let result = SourcesSyncMerge.merge(local: empty, remote: remote, base: nil, now: Self.now)
        #expect(result.effects.added == [s1.id, s2.id])
        #expect(result.effects.deleted.isEmpty)
        #expect(Self.names(result.merged) == ["A", "B"])
    }

    @Test func joiningAddsLocalOnlyWithoutDisturbingCloudOrder() {
        let c1 = Self.src("C1"), c2 = Self.src("C2"), l = Self.src("L")
        let cloud = Self.doc([c2, c1], Self.st(10, 0, Self.b))
        let joined = cloud.joining([l, c1], stamp: Self.st(20))
        #expect(Self.names(joined) == ["C2", "C1", "L"])
        #expect(cloud.joining([c1], stamp: Self.st(20)) == cloud)  // nothing live added: nothing restamped
    }

    @Test func joiningSkipsTombstonedIDsAndLeavesOrderAlone() {
        let c = Self.src("C"), gone = Self.src("Gone")
        var cloud = Self.doc([c, gone], Self.st(1, 0, Self.b))
        cloud = cloud.recording(from: [c, gone], to: [c], stamp: Self.st(5, 0, Self.b))
        let joined = cloud.joining([gone], stamp: Self.st(9))
        #expect(joined == cloud)
        #expect(Self.names(joined) == ["C"])
    }

    // MARK: tombstones

    @Test func tombstonedDeleteBeatsStaleRemote() {
        let s = Self.src("A")
        let stale = Self.doc([s], Self.st(1, 0, Self.b))
        let deleted = Self.doc([s], Self.st(1)).recording(from: [s], to: [], stamp: Self.st(5))
        #expect(deleted.records[s.id] == nil)
        for (l, r) in [(deleted, stale), (stale, deleted)] {
            let result = SourcesSyncMerge.merge(local: l, remote: r, base: nil, now: Self.now)
            #expect(result.merged.sources.isEmpty)
        }
        let result = SourcesSyncMerge.merge(local: stale, remote: deleted, base: nil, now: Self.now)
        #expect(result.effects.deleted == [s.id])
    }

    @Test func tombstoneRemovesOnlyWhenStrictlyNewer() {
        let s = Self.src("A")
        var doc = Self.doc([s], Self.st(5))
        doc.tombstones[s.id] = Self.st(5)  // equal: record stays
        #expect(doc.sources.count == 1)
        doc.tombstones[s.id] = Self.st(5, 1)  // strictly newer: removed
        #expect(doc.sources.isEmpty)
    }

    @Test func editNewerThanTombstoneResurrects() {
        let s = Self.src("A")
        let deleted = Self.doc([s], Self.st(1)).recording(from: [s], to: [], stamp: Self.st(5))
        let edited = Self.doc([Self.src("A2", id: s.id, added: 1_700_000_000)], Self.st(9, 0, Self.b))
        #expect(Self.names(deleted.merged(with: edited)) == ["A2"])
        #expect(Self.names(edited.merged(with: deleted)) == ["A2"])
    }

    @Test func absenceIsNeverDeletion() {
        let s = Self.src("A")
        let local = Self.doc([s], Self.st(1))
        let remote = SourcesSyncDocument(order: LWWRegister(value: [], stamp: Self.st(9, 0, Self.b)))
        let result = SourcesSyncMerge.merge(local: local, remote: remote, base: nil, now: Self.now)
        #expect(result.merged.sources.map(\.id) == [s.id])
        #expect(result.effects.deleted.isEmpty)
    }

    @Test func tombstonesPruneAtNinetyDays() {
        let old = Self.src("Old"), recent = Self.src("Recent")
        let day = 24.0 * 60 * 60
        let oldStamp = Self.st(Int64((Self.now.timeIntervalSince1970 - 91 * day) * 1000))
        let recentStamp = Self.st(Int64((Self.now.timeIntervalSince1970 - 89 * day) * 1000))
        var doc = Self.doc([old, recent], Self.st(1))
        doc = doc.recording(from: [old, recent], to: [], stamp: oldStamp)
        doc.tombstones[recent.id] = recentStamp
        // A stale replica's merge brought the beaten content back: it is hidden but present.
        let stale = Self.doc([old, recent], Self.st(1, 0, Self.b))
        doc = doc.merged(with: stale)
        #expect(doc.records[old.id] != nil && doc.records[recent.id] != nil)
        #expect(doc.sources.isEmpty)
        doc.pruneTombstones(olderThan: Self.now.addingTimeInterval(-SyncBudget.tombstoneRetention))
        #expect(doc.tombstones[old.id] == nil)
        #expect(doc.records[old.id] == nil)  // beaten content goes with its pruned tombstone
        #expect(doc.tombstones[recent.id] == recentStamp)
        #expect(doc.records[recent.id] != nil)  // inside retention: both stay
    }

    @Test func recordingDeleteMustBeStrictlyNewerThanTheRecord() {
        let s = Self.src("A")
        let doc = Self.doc([s], Self.st(10))
        // Equal and older delete stamps change NOTHING (record and tombstones both untouched).
        for stamp in [Self.st(10), Self.st(9), Self.st(10, 0, Self.b).self] where stamp <= doc.records[s.id]!.latestStamp {
            let after = doc.recording(from: [s], to: [], stamp: stamp)
            #expect(after == doc, "\(stamp)")
            #expect(Self.names(after) == ["A"])
        }
        // Strictly newer deletes.
        let newer = doc.recording(from: [s], to: [], stamp: Self.st(10, 1))
        #expect(newer.records[s.id] == nil)
        #expect(newer.tombstones[s.id] == Self.st(10, 1))
        #expect(newer.sources.isEmpty)
        // An existing strictly-newer tombstone beats the record even when the new stamp is older.
        var held = doc
        held.tombstones[s.id] = Self.st(20)
        let again = held.recording(from: [s], to: [], stamp: Self.st(15))
        #expect(again.records[s.id] == nil)
        #expect(again.tombstones[s.id] == Self.st(20))
    }

    @Test func pathOnlyEditNeverRevivesARemotelyTombstonedSource() {
        // KVS holds only a tombstone for S; this device still has S locally and edits only its path.
        let s = Self.src("S", server: "https://a/one", username: "u", kind: .xtream)
        let other = Self.src("O", added: 1)
        let kvs = Self.doc([other, s], Self.st(1)).recording(from: [other, s], to: [other], stamp: Self.st(5, 0, Self.b))
        #expect(kvs.records[s.id] == nil && kvs.tombstones[s.id] == Self.st(5, 0, Self.b))
        var edited = s
        edited.xtreamServer = URL(string: "https://a/two")  // origin unchanged: identical projection
        let after = kvs.recording(from: [other, s], to: [other, edited], stamp: Self.st(9))
        #expect(after == kvs)  // no insert, no restamp, tombstone stands, order untouched
        // Old and new both hold S: an edit is not an addition, so even a real change does not re-insert it.
        let renamed = kvs.recording(from: [other, s], to: [other, Self.src("S2", id: s.id, server: "https://a/one", username: "u", kind: .xtream)], stamp: Self.st(9))
        #expect(renamed.records[s.id] == nil && renamed.tombstones[s.id] == Self.st(5, 0, Self.b))
        #expect(Self.names(renamed) == ["O"])
    }

    @Test func genuinelyNewLocalSourceStillInsertsWithTheFreshStamp() throws {
        let a = Self.src("A", added: 1), n = Self.src("N", server: "https://n", username: "u", kind: .xtream, added: 2)
        let base = Self.doc([a], Self.st(1))
        let after = base.recording(from: [a], to: [a, n], stamp: Self.st(7))
        let record = try #require(after.records[n.id])
        #expect(record.latestStamp == Self.st(7) && record.name.stamp == Self.st(7) && record.isEnabled.stamp == Self.st(7))
        #expect(Self.names(after) == ["A", "N"] && after.order.stamp == Self.st(7))
        #expect(after.records[a.id] == base.records[a.id])
        // A locally RE-ADDED source (absent from the old local list) is a genuine addition over a remote tombstone.
        let tombed = base.recording(from: [a], to: [], stamp: Self.st(5, 0, Self.b))
        let readded = tombed.recording(from: [], to: [a], stamp: Self.st(9))
        #expect(Self.names(readded) == ["A"] && readded.records[a.id]?.latestStamp == Self.st(9))
        // Same when a stale replica's merge brought the beaten content back (present but hidden).
        let hidden = tombed.merged(with: base)
        #expect(hidden.records[a.id] != nil && hidden.sources.isEmpty)
        let readdedOverHidden = hidden.recording(from: [], to: [a], stamp: Self.st(9))
        #expect(Self.names(readdedOverHidden) == ["A"] && readdedOverHidden.records[a.id]?.latestStamp == Self.st(9))
    }

    @Test func urlShapedNameSyncsWithAnEmptyNameInPlaceAndARenameRestampsOnlyTheName() throws {
        let bad = Self.src("http://h/?name", server: "http://h", kind: .xtream)  // URL-shaped name: emptied, never skipped
        let first = Self.src("First", added: 1), last = Self.src("Last", added: 9)
        let base = Self.doc([first, bad, last], Self.st(1))
        #expect(Self.names(base) == ["First", "", "Last"])
        let fixed = Self.src("Fixed", id: bad.id, server: "http://h", kind: .xtream)
        let after = base.recording(from: [first, bad, last], to: [first, fixed, last], stamp: Self.st(5))
        #expect(Self.names(after) == ["First", "Fixed", "Last"])
        #expect(after.order.stamp == Self.st(1))  // membership and order did not change
        let record = try #require(after.records[bad.id])
        #expect(record.name.stamp == Self.st(5) && record.xtreamServer.stamp == Self.st(1) && record.kind.stamp == Self.st(1))
        // One URL-shaped name for another projects identically: nothing is restamped.
        let other = Self.src("https://x/?y", id: bad.id, server: "http://h", kind: .xtream)
        #expect(base.recording(from: [first, bad, last], to: [first, other, last], stamp: Self.st(5)) == base)
    }

    @Test func pathOnlyEditLeavesAForeignKVSServerAndItsStampUntouched() throws {
        // KVS holds https://b (a newer edit from elsewhere) while this device still holds https://a/one locally.
        let local = Self.src("X", server: "https://a/one", username: "u", kind: .xtream)
        let seed = Self.doc([local], Self.st(1))
        let remote = seed.recording(
            from: [local], to: [Self.src("X", id: local.id, server: "https://b", username: "u", kind: .xtream)],
            stamp: Self.st(5, 0, Self.b))
        let kvs = seed.merged(with: remote)
        #expect(kvs.records[local.id]?.xtreamServer.value?.absoluteString == "https://b")
        var edited = local
        edited.xtreamServer = URL(string: "https://a/two")  // the origin (https://a) is unchanged
        let after = kvs.recording(from: [local], to: [edited], stamp: Self.st(9))
        #expect(after == kvs)
        let record = try #require(after.records[local.id])
        #expect(record.xtreamServer.value?.absoluteString == "https://b" && record.xtreamServer.stamp == Self.st(5, 0, Self.b))
    }

    @Test func conflictNeedsALiveAncestor() {
        let s = Self.src("Orig")
        let seed = Self.doc([s], Self.st(1))
        // The shared base held the source as deleted: no shared ancestor, so LWW decides silently.
        var base = seed
        base.tombstones[s.id] = Self.st(2)
        let local = seed.recording(from: [s], to: [Self.src("Mine", id: s.id)], stamp: Self.st(5, 0, Self.a))
        let remote = seed.recording(from: [s], to: [Self.src("Theirs", id: s.id)], stamp: Self.st(6, 0, Self.b))
        #expect(!base.isLive(base.records[s.id]!))
        let result = SourcesSyncMerge.merge(local: local, remote: remote, base: base, now: Self.now)
        #expect(result.conflicts.isEmpty)
        #expect(Self.names(result.merged) == ["Theirs"])
    }

    @Test func portOnlyServerDifferenceShowsNoRowButAppliesLWW() {
        let s = Self.src("X", server: "https://h.example:1", username: "u", kind: .xtream)
        let base = Self.doc([s], Self.st(1))
        func variant(_ port: Int, _ stamp: SyncStamp) -> SourcesSyncDocument {
            base.recording(
                from: [s], to: [Self.src("X", id: s.id, server: "https://h.example:\(port)", username: "u", kind: .xtream)],
                stamp: stamp)
        }
        let loser = variant(2, Self.st(5, 0, Self.a)), winner = variant(3, Self.st(6, 0, Self.b))
        let losing = SourcesSyncMerge.merge(local: loser, remote: winner, base: base, now: Self.now)
        let winning = SourcesSyncMerge.merge(local: winner, remote: loser, base: base, now: Self.now)
        #expect(losing.conflicts.isEmpty && winning.conflicts.isEmpty)
        #expect(losing.merged == winning.merged)
        #expect(losing.merged.sources.first?.xtreamServer?.absoluteString == "https://h.example:3")
        #expect(losing.effects.connectionChanged == [s.id])  // the losing replica must reconnect
        #expect(winning.effects.connectionChanged.isEmpty)  // the winning replica changes nothing
    }

    // MARK: conflicts

    static func renameBoth() -> (base: SourcesSyncDocument, local: SourcesSyncDocument, remote: SourcesSyncDocument, id: SourceID) {
        let s = src("Orig")
        let base = doc([s], st(1))
        let local = base.recording(from: [s], to: [src("Mine", id: s.id)], stamp: st(5, 0, a))
        let remote = base.recording(from: [s], to: [src("Theirs", id: s.id)], stamp: st(6, 0, b))
        return (base, local, remote, s.id)
    }

    @Test func renameOnBothSidesGivesOneConflictWithSameWinnerEitherOrder() throws {
        let (base, local, remote, id) = Self.renameBoth()
        let one = SourcesSyncMerge.merge(local: local, remote: remote, base: base, now: Self.now)
        let two = SourcesSyncMerge.merge(local: remote, remote: local, base: base, now: Self.now)
        #expect(one.merged == two.merged)
        #expect(one.conflicts == two.conflicts)
        let conflict = try #require(one.conflicts.first)
        #expect(one.conflicts.count == 1)
        #expect(conflict.sourceID == id && conflict.field == .name)
        #expect(conflict.kept == "Theirs" && conflict.other == "Mine")
        #expect(Self.names(one.merged) == ["Theirs"])
        #expect(conflict.detectedAt == Self.now)
    }

    @Test func oneSidedRenameIsRenamedWithNoConflict() {
        let s = Self.src("Orig")
        let base = Self.doc([s], Self.st(1))
        let remote = base.recording(from: [s], to: [Self.src("New", id: s.id)], stamp: Self.st(6, 0, Self.b))
        let result = SourcesSyncMerge.merge(local: base, remote: remote, base: base, now: Self.now)
        #expect(result.effects.renamed == [s.id])
        #expect(result.effects.connectionChanged.isEmpty)
        #expect(result.conflicts.isEmpty)
    }

    @Test func serverAndUsernameChangesAreConnectionChanged() {
        let s = Self.src("X", server: "https://a.example", username: "u", kind: .xtream)
        let base = Self.doc([s], Self.st(1))
        let server = base.recording(
            from: [s], to: [Self.src("X", id: s.id, server: "https://b.example", username: "u", kind: .xtream)],
            stamp: Self.st(6, 0, Self.b))
        #expect(SourcesSyncMerge.merge(local: base, remote: server, base: base, now: Self.now).effects.connectionChanged == [s.id])
        let user = base.recording(
            from: [s], to: [Self.src("X", id: s.id, server: "https://a.example", username: "v", kind: .xtream)],
            stamp: Self.st(6, 0, Self.b))
        let result = SourcesSyncMerge.merge(local: base, remote: user, base: base, now: Self.now)
        #expect(result.effects.connectionChanged == [s.id])
        #expect(result.conflicts.isEmpty)
    }

    @Test func enabledOnlyChangeIsEnabledChangedWithNoConflict() {
        let s = Self.src("X")
        let base = Self.doc([s], Self.st(1))
        let localEdit = base.recording(from: [s], to: [Self.src("X", id: s.id, enabled: false)], stamp: Self.st(5))
        let remoteEdit = base.recording(from: [s], to: [Self.src("X", id: s.id, enabled: true, added: 1_700_000_000)], stamp: Self.st(6, 0, Self.b))
        let result = SourcesSyncMerge.merge(local: base, remote: localEdit, base: base, now: Self.now)
        #expect(result.effects.enabledChanged == [s.id])
        #expect(result.conflicts.isEmpty)
        #expect(SourcesSyncMerge.merge(local: localEdit, remote: remoteEdit, base: base, now: Self.now).conflicts.isEmpty)
    }

    @Test func noBaseMeansNoConflicts() {
        let (_, local, remote, _) = Self.renameBoth()
        #expect(SourcesSyncMerge.merge(local: local, remote: remote, base: nil, now: Self.now).conflicts.isEmpty)
    }

    @Test func serverConflictShowsHostOnly() throws {
        let s = Self.src("X", server: "https://a.example", username: "u", kind: .xtream)
        let base = Self.doc([s], Self.st(1))
        func variant(_ server: String, _ stamp: SyncStamp) -> SourcesSyncDocument {
            base.recording(from: [s], to: [Self.src("X", id: s.id, server: server, username: "u", kind: .xtream)], stamp: stamp)
        }
        let local = variant("http://host-one:8080/base", Self.st(5)), remote = variant("https://host-two:9090/other", Self.st(6, 0, Self.b))
        let result = SourcesSyncMerge.merge(local: local, remote: remote, base: base, now: Self.now)
        let conflict = try #require(result.conflicts.first)
        #expect(conflict.field == .xtreamServer)
        #expect(conflict.kept == "host-two" && conflict.other == "host-one")
        #expect(!(conflict.kept + conflict.other).contains(":"))
    }

    @Test func hostileServerRecordCannotExistSoConflictStringsStayClean() throws {
        // A hostile URL cannot enter a record (the init throws); an honest origin shows as its host only.
        let id = SourceID.new()
        let hostile = URL(string: "http://u:p@host:8080/get.php?password=x")
        func record(_ server: URL?, _ stamp: SyncStamp) throws -> SourceSyncRecord {
            try SourceSyncRecord(
                id: id, addedAt: Self.now, name: LWWRegister(value: "X", stamp: Self.st(1)),
                kind: LWWRegister(value: .xtream, stamp: Self.st(1)),
                xtreamServer: LWWRegister(value: server, stamp: stamp),
                xtreamUsername: LWWRegister(value: nil, stamp: Self.st(1)),
                hasGuideOverride: LWWRegister(value: false, stamp: Self.st(1)),
                isEnabled: LWWRegister(value: true, stamp: Self.st(1)))
        }
        func doc(_ r: SourceSyncRecord) -> SourcesSyncDocument {
            SourcesSyncDocument(records: [id: r], order: LWWRegister(value: [id], stamp: Self.st(1)))
        }
        #expect(throws: (any Error).self) { try record(hostile, Self.st(5)) }
        let base = doc(try record(URL(string: "https://base.example"), Self.st(1)))
        let local = doc(try record(URL(string: "http://host:8080"), Self.st(5)))
        let remote = doc(try record(URL(string: "https://other.example"), Self.st(6, 0, Self.b)))
        let result = SourcesSyncMerge.merge(local: local, remote: remote, base: base, now: Self.now)
        let conflict = try #require(result.conflicts.first)
        let text = conflict.kept + "|" + conflict.other
        #expect(text == "other.example|host")
        for needle in ["u:p", "password", "get.php", "8080", "http"] { #expect(!text.contains(needle)) }
        let syncJSON = String(decoding: try SyncCoding.encode(result.conflicts), as: UTF8.self)
        for needle in ["u:p", "password", "get.php", "8080"] { #expect(!syncJSON.contains(needle)) }
    }

    @Test func emailUsernameNeverAppearsInConflictRows() {
        #expect(SyncConflict.displayText("someone@example.com") == SyncConflict.redacted)
    }

    // MARK: order

    @Test func concurrentReorderKeepsAllIDs() {
        let s1 = Self.src("1", added: 1), s2 = Self.src("2", added: 2), s3 = Self.src("3", added: 3)
        let base = Self.doc([s1, s2, s3], Self.st(1))
        let x = base.recording(from: [s1, s2, s3], to: [s3, s1, s2], stamp: Self.st(5, 0, Self.a))
        let y = base.recording(from: [s1, s2, s3], to: [s2, s3, s1], stamp: Self.st(6, 0, Self.b))
        let xy = x.merged(with: y), yx = y.merged(with: x)
        #expect(xy == yx)
        #expect(Set(xy.sources.map(\.id)) == [s1.id, s2.id, s3.id])
        #expect(Self.names(xy) == ["2", "3", "1"])
        let result = SourcesSyncMerge.merge(local: x, remote: y, base: base, now: Self.now)
        #expect(result.effects.reordered)
        #expect(result.conflicts.isEmpty)
    }

    @Test func unorderedLiveSourcesFollowByAddedAtThenID() {
        let early = Self.src("early", added: 1), late = Self.src("late", added: 9)
        var doc = Self.doc([], Self.st(1))
        doc.records[late.id] = SourceSyncProjection.record(from: late, stamp: Self.st(1))
        doc.records[early.id] = SourceSyncProjection.record(from: early, stamp: Self.st(1))
        #expect(Self.names(doc) == ["early", "late"])
    }

    @Test func removalOnlyDoesNotRestampOrder() {
        let s1 = Self.src("1"), s2 = Self.src("2")
        let base = Self.doc([s1, s2], Self.st(1))
        let after = base.recording(from: [s1, s2], to: [s2], stamp: Self.st(5))
        #expect(after.order.stamp == Self.st(1))
        #expect(Self.names(after) == ["2"])
    }

    // MARK: recording / laws

    @Test func recordingStampsOnlyChangedFields() throws {
        let s = Self.src("X", server: "https://h", username: "u", kind: .xtream, enabled: true)
        let base = Self.doc([s], Self.st(1))
        let edits: [(String, (inout Source) -> Void)] = [
            ("name", { $0.name = "Y" }), ("kind", { $0.kind = .m3u }),
            ("server", { $0.xtreamServer = URL(string: "https://other") }),
            ("username", { $0.xtreamUsername = "v" }), ("override", { $0.hasGuideOverride = true }),
            ("enabled", { $0.isEnabled = false }),
        ]
        for (index, (label, edit)) in edits.enumerated() {
            var edited = s
            edit(&edited)
            let record = try #require(base.recording(from: [s], to: [edited], stamp: Self.st(7)).records[s.id])
            let stamps = [record.name.stamp, record.kind.stamp, record.xtreamServer.stamp,
                          record.xtreamUsername.stamp, record.hasGuideOverride.stamp, record.isEnabled.stamp]
            for (field, stamp) in stamps.enumerated() {
                #expect(stamp == (field == index ? Self.st(7) : Self.st(1)), "\(label) edit, field \(field)")
            }
            #expect(base.recording(from: [s], to: [edited], stamp: Self.st(7)).order.stamp == Self.st(1))
        }
    }

    @Test func recordingAddsAUrlShapedNameSourceWithAnEmptyName() throws {
        let bad = Self.src("https://evil/?x=1", server: "http://host", username: "u", kind: .xtream)
        let after = Self.doc([], Self.st(1)).recording(from: [], to: [bad], stamp: Self.st(2))
        let record = try #require(after.records[bad.id])
        #expect(record.name.value == "" && record.xtreamUsername.value == "u")
        #expect(record.xtreamServer.value?.absoluteString == "http://host")
        #expect(after.sources.map(\.id) == [bad.id])
    }

    @Test func mergeLawsOnThreeStates() {
        let s1 = Self.src("1", added: 1), s2 = Self.src("2", added: 2)
        let x = Self.doc([s1, s2], Self.st(1, 0, Self.a))
        let y = x.recording(from: [s1, s2], to: [Self.src("1b", id: s1.id, added: 1), s2], stamp: Self.st(4, 0, Self.b))
        let z = x.recording(from: [s1, s2], to: [s1], stamp: Self.st(3, 0, Self.a))
        #expect(x.merged(with: y) == y.merged(with: x))
        #expect(x.merged(with: x) == x)
        #expect(x.merged(with: y).merged(with: z) == x.merged(with: y.merged(with: z)))
        #expect(y.merged(with: z).merged(with: x) == x.merged(with: y).merged(with: z))
        let result = SourcesSyncMerge.merge(local: y, remote: y, base: y, now: Self.now)
        #expect(result.merged == y && result.effects.isEmpty && result.conflicts.isEmpty)
    }

    @Test func documentRoundTripsCanonically() throws {
        let s1 = Self.src("1"), s2 = Self.src("2")
        let d = Self.doc([s1, s2], Self.st(1)).recording(from: [s1, s2], to: [s2], stamp: Self.st(5))
        let data = try SyncCoding.encode(d)
        let back = try SyncCoding.decode(SourcesSyncDocument.self, from: data)
        #expect(back == d)
        #expect(try SyncCoding.encode(back) == data)
    }

    @Test func equalStampTieFallsBackToByteTieBreakBothOrders() {
        let s = Self.src("Orig")
        let base = Self.doc([s], Self.st(1))
        let x = base.recording(from: [s], to: [Self.src("Alpha", id: s.id)], stamp: Self.st(5))
        let y = base.recording(from: [s], to: [Self.src("Zulu", id: s.id)], stamp: Self.st(5))
        #expect(x.merged(with: y) == y.merged(with: x))
        #expect(Self.names(x.merged(with: y)) == ["Zulu"])
    }
}
