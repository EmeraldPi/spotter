import Foundation
import Testing

@testable import CloudSync

struct RegisterTests {
    typealias R = LWWRegister<String>
    static let a = StampTests.devA
    static let b = StampTests.devB

    @Test func higherStampWins() {
        let old = R(value: "old", stamp: SyncStamp(millis: 1, counter: 0, device: Self.a))
        let new = R(value: "new", stamp: SyncStamp(millis: 2, counter: 0, device: Self.a))
        #expect(old.merged(with: new).value == "new")
        #expect(new.merged(with: old).value == "new")
    }

    @Test func tieBreaksByDeviceUUIDString() {
        let x = R(value: "fromA", stamp: SyncStamp(millis: 1, counter: 0, device: Self.a))
        let y = R(value: "fromB", stamp: SyncStamp(millis: 1, counter: 0, device: Self.b))
        #expect(x.merged(with: y).value == "fromB")
        #expect(y.merged(with: x).value == "fromB")
    }

    @Test func mergeLawsOnFixedTable() {
        let states = [
            R(value: "p", stamp: SyncStamp(millis: 1, counter: 0, device: Self.a)),
            R(value: "q", stamp: SyncStamp(millis: 1, counter: 0, device: Self.b)),
            R(value: "r", stamp: SyncStamp(millis: 3, counter: 2, device: Self.a)),
        ]
        for x in states {
            #expect(x.merged(with: x) == x)
            for y in states {
                #expect(x.merged(with: y) == y.merged(with: x))
                for z in states {
                    #expect(x.merged(with: y).merged(with: z) == x.merged(with: y.merged(with: z)))
                }
            }
        }
    }

    @Test func equalStampDifferentValuesMergeCommutatively() {
        let stamp = SyncStamp(millis: 7, counter: 1, device: Self.a)
        let x = R(value: "alpha", stamp: stamp)
        let y = R(value: "beta", stamp: stamp)
        let z = R(value: "gamma", stamp: stamp)
        #expect(x.merged(with: y) == y.merged(with: x))
        #expect(x.merged(with: y).value == "beta")
        #expect(x.merged(with: y).merged(with: z) == x.merged(with: y.merged(with: z)))
        #expect(x.merged(with: x) == x)
    }

    @Test func sameMillisecondDatesCommuteOnTheWire() throws {
        let stamp = SyncStamp(millis: 9, counter: 0, device: Self.a)
        let x = LWWRegister(value: Date(timeIntervalSince1970: 1.1231), stamp: stamp)
        let y = LWWRegister(value: Date(timeIntervalSince1970: 1.1234), stamp: stamp)
        #expect(try SyncCoding.encode(x) == SyncCoding.encode(y))
        let xy = try SyncCoding.encode(x.merged(with: y))
        let yx = try SyncCoding.encode(y.merged(with: x))
        #expect(xy == yx)
        let a = try SyncCoding.decode(LWWRegister<Date>.self, from: xy)
        let b = try SyncCoding.decode(LWWRegister<Date>.self, from: yx)
        #expect(a == b)
        var s1 = LWWElementSet<String, Date>(); s1.insert(x.value, for: "k", at: stamp)
        var s2 = LWWElementSet<String, Date>(); s2.insert(y.value, for: "k", at: stamp)
        #expect(try SyncCoding.encode(s1.merged(with: s2)) == SyncCoding.encode(s2.merged(with: s1)))
    }

    @Test func byteOrderTripleWithNonCanonicalStringsIsAssociative() {
        let stamp = SyncStamp(millis: 4, counter: 0, device: Self.a)
        let composed = R(value: "caf\u{E9}", stamp: stamp)
        let decomposed = R(value: "cafe\u{301}", stamp: stamp)
        let plain = R(value: "cafe", stamp: stamp)
        let all = [composed, decomposed, plain]
        #expect(composed.value == decomposed.value)  // Swift equality ignores canonical equivalence
        for x in all { for y in all { for z in all {
            let l = x.merged(with: y).merged(with: z)
            let r = x.merged(with: y.merged(with: z))
            #expect(Array(l.value.utf8) == Array(r.value.utf8))
            #expect(Array(x.merged(with: y).value.utf8) == Array(y.merged(with: x).value.utf8))
        } } }
        var s: [LWWElementSet<String, String>] = []
        for r in all { var e = LWWElementSet<String, String>(); e.insert(r.value, for: "k", at: stamp); s.append(e) }
        for x in s { for y in s { for z in s {
            let l = x.merged(with: y).merged(with: z).live["k"]!
            let r = x.merged(with: y.merged(with: z)).live["k"]!
            #expect(Array(l.utf8) == Array(r.utf8))
        } } }
    }

    struct Poison: Codable, Equatable, Sendable {
        var ok: Bool
        func encode(to encoder: any Encoder) throws {
            if !ok { throw EncodingError.invalidValue(self, .init(codingPath: [], debugDescription: "no")) }
            var c = encoder.singleValueContainer(); try c.encode("fine")
        }
        init(ok: Bool) { self.ok = ok }
        init(from decoder: any Decoder) throws { ok = true }
    }

    @Test func oneSidedEncodeFailurePicksEncodableSide() {
        let stamp = SyncStamp(millis: 4, counter: 0, device: Self.a)
        let good = LWWRegister(value: Poison(ok: true), stamp: stamp)
        let bad = LWWRegister(value: Poison(ok: false), stamp: stamp)
        #expect(good.merged(with: bad).value.ok)
        #expect(bad.merged(with: good).value.ok)
        var g = LWWElementSet<String, Poison>(); g.insert(Poison(ok: true), for: "k", at: stamp)
        var b = LWWElementSet<String, Poison>(); b.insert(Poison(ok: false), for: "k", at: stamp)
        #expect(g.merged(with: b).live["k"]?.ok == true)
        #expect(b.merged(with: g).live["k"]?.ok == true)
    }
}
