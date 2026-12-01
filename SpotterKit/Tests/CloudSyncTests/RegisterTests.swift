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

    @Test func sameMillisecondDatesMergeCommutativelyWithEqualDecodedValues() throws {
        let stamp = SyncStamp(millis: 9, counter: 0, device: Self.a)
        let x = LWWRegister(value: Date(timeIntervalSince1970: 1.1231), stamp: stamp)
        let y = LWWRegister(value: Date(timeIntervalSince1970: 1.1234), stamp: stamp)
        #expect(try SyncCoding.encode(x) == SyncCoding.encode(y))
        #expect(x.merged(with: y) == y.merged(with: x))
        let decoded = try SyncCoding.decode(LWWRegister<Date>.self, from: SyncCoding.encode(x))
        #expect(decoded.value == x.merged(with: y).value)
        #expect(try SyncCoding.decode(LWWRegister<Date>.self, from: SyncCoding.encode(y)) == decoded)
        // Set elements behave the same.
        var s1 = LWWElementSet<String, Date>(); s1.insert(x.value, for: "k", at: stamp)
        var s2 = LWWElementSet<String, Date>(); s2.insert(y.value, for: "k", at: stamp)
        #expect(s1.merged(with: s2) == s2.merged(with: s1))
    }
}
