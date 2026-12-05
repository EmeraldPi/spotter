import Foundation
import Testing

@testable import CloudSync

struct StampTests {
    static let devA = DeviceID(rawValue: UUID(uuidString: "00000000-0000-0000-0000-00000000000A")!)
    static let devB = DeviceID(rawValue: UUID(uuidString: "00000000-0000-0000-0000-00000000000B")!)

    @Test func orderIsLexicographicMillisCounterDevice() {
        let a = SyncStamp(millis: 5, counter: 0, device: Self.devA)
        #expect(a < SyncStamp(millis: 6, counter: 0, device: Self.devA))
        #expect(a < SyncStamp(millis: 5, counter: 1, device: Self.devA))
        #expect(a < SyncStamp(millis: 5, counter: 0, device: Self.devB))
        #expect(SyncStamp(millis: 5, counter: 9, device: Self.devB) < SyncStamp(millis: 6, counter: 0, device: Self.devA))
    }

    @Test func tickIsMonotonicAcrossBackwardWallClock() {
        var clock = HybridClock(device: Self.devA, last: nil)
        let s1 = clock.tick(now: Date(timeIntervalSince1970: 100))
        let s2 = clock.tick(now: Date(timeIntervalSince1970: 100))
        let s3 = clock.tick(now: Date(timeIntervalSince1970: 50))
        #expect(s1 < s2)
        #expect(s2 < s3)
        #expect(s1.millis == 100_000)
        #expect(s2.counter == 1)
        let s4 = clock.tick(now: Date(timeIntervalSince1970: 200))
        #expect(s4.millis == 200_000 && s4.counter == 0)
    }

    @Test func observeFutureStampKeepsNextTickAboveIt() {
        var clock = HybridClock(device: Self.devA, last: nil)
        let future = SyncStamp(millis: 9_000_000, counter: 7, device: Self.devB)
        clock.observe(future)
        let next = clock.tick(now: Date(timeIntervalSince1970: 1))
        #expect(next > future)
        #expect(next.device == Self.devA)
        // Observing an older stamp never lowers the clock.
        clock.observe(SyncStamp(millis: 1, counter: 0, device: Self.devB))
        #expect(clock.tick(now: Date(timeIntervalSince1970: 1)) > next)
    }

    @Test func counterOverflowAdvancesMillis() {
        var clock = HybridClock(
            device: Self.devA, last: SyncStamp(millis: 10, counter: .max, device: Self.devA))
        let s = clock.tick(now: Date(timeIntervalSince1970: 0))
        #expect(s > SyncStamp(millis: 10, counter: .max, device: Self.devA))
    }

    @Test func deviceIDRoundTripsAsPlainUUIDString() throws {
        let data = try SyncCoding.encode(Self.devA)
        #expect(String(decoding: data, as: UTF8.self) == "\"00000000-0000-0000-0000-00000000000A\"")
        #expect(try SyncCoding.decode(DeviceID.self, from: data) == Self.devA)
        #expect(DeviceID.new() != DeviceID.new())
    }

    @Test func fullRangeStampsNeverTrap() {
        // Counter rollover below the top advances millis with checked arithmetic.
        var roll = HybridClock(device: Self.devA, last: SyncStamp(millis: 10, counter: .max, device: Self.devA))
        #expect(roll.tick(now: Date(timeIntervalSince1970: 0)) == SyncStamp(millis: 11, counter: 0, device: Self.devA))
        // Absurd wall clocks saturate instead of trapping, and every result decodes.
        var c = HybridClock(device: Self.devA, last: nil)
        for t in [Double.infinity, -.infinity, .nan, 1e300] {
            #expect(Self.decodes(c.tick(now: Date(timeIntervalSince1970: t))))
        }
    }

    @Test func wallClockSaturatesBelowTerminalMillis() {
        for t in [Double.infinity, 1e300, 9.3e15] {
            var c = HybridClock(device: Self.devA, last: nil)
            let s = c.tick(now: Date(timeIntervalSince1970: t))
            #expect(s.millis == .max - 1 && s.counter == 0)
        }
    }

    @Test func observeRejectsOnlyTheTerminalStamp() {
        // The terminal stamp is ignored: the next tick follows the wall clock.
        var clock = HybridClock(device: Self.devA, last: nil)
        clock.observe(SyncStamp(millis: .max, counter: .max, device: Self.devB))
        #expect(clock.tick(now: Date(timeIntervalSince1970: 100)) == SyncStamp(millis: 100_000, counter: 0, device: Self.devA))
        // A valid rollover stamp (max, 0) is observed: the next tick is strictly greater, at an ordinary wall time.
        let rollover = SyncStamp(millis: .max, counter: 0, device: Self.devB)
        clock.observe(rollover)
        let next = clock.tick(now: Date(timeIntervalSince1970: 100))
        #expect(next > rollover && next.millis == .max && next.counter == 1 && Self.decodes(next))
        // Other valid millis-max stamps are observed too.
        var c2 = HybridClock(device: Self.devA, last: nil)
        c2.observe(SyncStamp(millis: .max, counter: 5, device: Self.devB))
        #expect(c2.tick(now: Date(timeIntervalSince1970: 1)) == SyncStamp(millis: .max, counter: 6, device: Self.devA))
        // Millis Int64.max - 1 is still observed.
        var c3 = HybridClock(device: Self.devA, last: nil)
        c3.observe(SyncStamp(millis: .max - 1, counter: 3, device: Self.devB))
        #expect(c3.tick(now: Date(timeIntervalSince1970: 100)) == SyncStamp(millis: .max - 1, counter: 4, device: Self.devA))
    }

    @Test func observedMaxMinusOneCounterHoldsWithoutEmittingTerminal() {
        // Round-4 hold semantics: (max, max - 1) is the last emittable stamp; the clock holds there.
        var clock = HybridClock(device: Self.devA, last: nil)
        clock.observe(SyncStamp(millis: .max, counter: .max - 1, device: Self.devB))
        for _ in 0..<3 {
            let s = clock.tick(now: Date(timeIntervalSince1970: 100))
            #expect(s == SyncStamp(millis: .max, counter: .max - 1, device: Self.devA) && Self.decodes(s))
        }
        // Observing the terminal stamp afterwards changes nothing.
        clock.observe(SyncStamp(millis: .max, counter: .max, device: Self.devB))
        #expect(Self.decodes(clock.tick(now: Date(timeIntervalSince1970: 100))))
    }

    @Test func restoredMillisMaxStateNeverEmitsTerminal() {
        for counter: UInt32 in [0, .max - 2, .max - 1, .max] {
            var clock = HybridClock(device: Self.devA, last: SyncStamp(millis: .max, counter: counter, device: Self.devA))
            for _ in 0..<4 {
                let s = clock.tick(now: Date(timeIntervalSince1970: 100))
                #expect(Self.decodes(s))
                #expect(!(s.millis == .max && s.counter == .max))
            }
        }
        // From (max, max - 2): one step to (max, max - 1), then hold there.
        var clock = HybridClock(device: Self.devA, last: SyncStamp(millis: .max, counter: .max - 2, device: Self.devA))
        #expect(clock.tick(now: Date(timeIntervalSince1970: 100)).counter == UInt32.max - 1)
        #expect(clock.tick(now: Date(timeIntervalSince1970: 100)) == SyncStamp(millis: .max, counter: .max - 1, device: Self.devA))
    }

    static func decodes(_ stamp: SyncStamp) -> Bool {
        guard let data = try? SyncCoding.encode(stamp) else { return false }
        return (try? SyncCoding.decode(SyncStamp.self, from: data)) == stamp
    }

    @Test func terminalStampDecodeThrowsButNeighboursDecode() throws {
        func json(_ m: String, _ c: UInt32) -> Data {
            Data("{\"counter\":\(c),\"device\":\"00000000-0000-0000-0000-00000000000A\",\"millis\":\(m)}".utf8)
        }
        let max = String(Int64.max)
        #expect(throws: (any Error).self) { try SyncCoding.decode(SyncStamp.self, from: json(max, .max)) }
        #expect(try SyncCoding.decode(SyncStamp.self, from: json(max, .max - 1)).counter == .max - 1)
        #expect(try SyncCoding.decode(SyncStamp.self, from: json(String(Int64.max - 1), .max)).millis == .max - 1)
        // Round trip of an ordinary stamp is byte-stable.
        let s = SyncStamp(millis: 3, counter: 2, device: Self.devA)
        #expect(try SyncCoding.decode(SyncStamp.self, from: SyncCoding.encode(s)) == s)
    }

    @Test func tickAndObserveAtLastMillisecond() {
        let edge = SyncStamp(millis: .max - 1, counter: .max, device: Self.devB)
        var clock = HybridClock(device: Self.devA, last: nil)
        clock.observe(edge)
        let t = clock.tick(now: Date(timeIntervalSince1970: 100))
        #expect(t.millis == .max && t.counter == 0 && t > edge)
        #expect(Self.decodes(t))
        let t2 = clock.tick(now: Date(timeIntervalSince1970: 100))
        #expect(t2 > t && Self.decodes(t2))
        // Restored (max - 1, max) without a wall-clock jump also rolls to (max, 0).
        var restored = HybridClock(device: Self.devA, last: edge)
        #expect(restored.tick(now: Date(timeIntervalSince1970: .infinity)) == SyncStamp(millis: .max, counter: 0, device: Self.devA))
    }
}
