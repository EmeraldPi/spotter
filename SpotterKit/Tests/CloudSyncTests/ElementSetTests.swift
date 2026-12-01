import Foundation
import Testing

@testable import CloudSync

struct ElementSetTests {
    typealias S = LWWElementSet<String, Int>
    static let a = StampTests.devA
    static let b = StampTests.devB
    static func st(_ m: Int64, _ c: UInt32 = 0, _ d: DeviceID = a) -> SyncStamp {
        SyncStamp(millis: m, counter: c, device: d)
    }

    @Test func insertThenRemoveThenReAdd() {
        var s = S()
        s.insert(1, for: "k", at: Self.st(1))
        #expect(s.live == ["k": 1])
        s.remove("k", at: Self.st(2))
        #expect(s.live.isEmpty)
        s.insert(2, for: "k", at: Self.st(3))
        #expect(s.live == ["k": 2])
    }

    @Test func staleInsertDoesNotResurrect() {
        var s = S()
        s.remove("k", at: Self.st(5))
        s.insert(9, for: "k", at: Self.st(4))
        #expect(s.live.isEmpty)
    }

    @Test func removeWinsOnlyOnStrictlyGreaterStamp() {
        var s = S()
        s.insert(1, for: "k", at: Self.st(5))
        s.remove("k", at: Self.st(5))
        #expect(s.live == ["k": 1])
        s.remove("k", at: Self.st(5, 1))
        #expect(s.live.isEmpty)
    }

    @Test func newerInsertReplacesElement() {
        var s = S()
        s.insert(1, for: "k", at: Self.st(1))
        s.insert(2, for: "k", at: Self.st(2))
        s.insert(3, for: "k", at: Self.st(1, 5))
        #expect(s.live == ["k": 2])
    }

    static func table() -> [S] {
        var x = S()
        x.insert(1, for: "k", at: st(1))
        x.insert(10, for: "m", at: st(1))
        var y = S()
        y.remove("k", at: st(2, 0, b))
        y.insert(20, for: "m", at: st(3, 0, b))
        var z = S()
        z.insert(5, for: "k", at: st(4))
        z.remove("m", at: st(2))
        z.insert(7, for: "n", at: st(1, 0, b))
        return [x, y, z]
    }

    @Test func mergeLaws() {
        let t = Self.table()
        for x in t {
            #expect(x.merged(with: x) == x)
            for y in t {
                #expect(x.merged(with: y) == y.merged(with: x))
                for z in t {
                    #expect(x.merged(with: y).merged(with: z) == x.merged(with: y.merged(with: z)))
                }
            }
        }
        let all = t[0].merged(with: t[1]).merged(with: t[2])
        #expect(all.live == ["k": 5, "m": 20, "n": 7])
    }

    @Test func pruneRemovesOldTombstonesOnly() {
        var s = S()
        s.remove("old", at: Self.st(1_000))
        s.remove("new", at: Self.st(9_000_000))
        s.insert(1, for: "live", at: Self.st(500))
        s.pruneTombstones(olderThan: Date(timeIntervalSince1970: 100))  // cutoff 100_000 ms
        #expect(s.tombstones.map(\.id) == ["new"])
        #expect(s.live == ["live": 1])
    }

    @Test func codableRoundTripIsByteStable() throws {
        let s = Self.table()[0].merged(with: Self.table()[1]).merged(with: Self.table()[2])
        let d1 = try SyncCoding.encode(s)
        let back = try SyncCoding.decode(S.self, from: d1)
        #expect(back == s)
        #expect(try SyncCoding.encode(back) == d1)
        // Insertion order must not change the bytes.
        let rev = Self.table()[2].merged(with: Self.table()[1]).merged(with: Self.table()[0])
        #expect(try SyncCoding.encode(rev) == d1)
    }

    @Test func equalStampDifferentElementsMergeCommutatively() {
        let stamp = Self.st(5)
        var x = S(); x.insert(1, for: "k", at: stamp)
        var y = S(); y.insert(2, for: "k", at: stamp)
        var z = S(); z.insert(3, for: "k", at: stamp)
        #expect(x.merged(with: y) == y.merged(with: x))
        #expect(x.merged(with: y).live == ["k": 2])
        #expect(x.merged(with: y).merged(with: z) == x.merged(with: y.merged(with: z)))
        // Direct inserts in either order converge too.
        var p = S(); p.insert(1, for: "k", at: stamp); p.insert(2, for: "k", at: stamp)
        var q = S(); q.insert(2, for: "k", at: stamp); q.insert(1, for: "k", at: stamp)
        #expect(p == q)
    }
}
