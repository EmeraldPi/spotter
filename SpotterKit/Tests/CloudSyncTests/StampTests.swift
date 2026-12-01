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

    @Test func fullRangeStampsAreObservedAndNeverTrap() {
        let near = SyncStamp(millis: .max, counter: 5, device: Self.devB)
        var clock = HybridClock(device: Self.devA, last: nil)
        clock.observe(near)
        let s = clock.tick(now: Date(timeIntervalSince1970: 100))
        #expect(s > near)  // accepted, not ignored
        var resumed = HybridClock(device: Self.devA, last: SyncStamp(millis: .max, counter: .max - 1, device: Self.devA))
        let t1 = resumed.tick(now: Date(timeIntervalSince1970: 100))
        #expect(t1.counter == .max)
        // Terminal saturation holds instead of trapping.
        let t2 = resumed.tick(now: Date(timeIntervalSince1970: 100))
        #expect(t2.millis == .max && t2.counter == .max)
        // Counter rollover below the top advances millis with checked arithmetic.
        var roll = HybridClock(device: Self.devA, last: SyncStamp(millis: 10, counter: .max, device: Self.devA))
        #expect(roll.tick(now: Date(timeIntervalSince1970: 0)) == SyncStamp(millis: 11, counter: 0, device: Self.devA))
        // Absurd wall clocks saturate instead of trapping.
        var c = HybridClock(device: Self.devA, last: nil)
        _ = c.tick(now: Date(timeIntervalSince1970: .infinity))
        _ = c.tick(now: Date(timeIntervalSince1970: -.infinity))
        _ = c.tick(now: Date(timeIntervalSince1970: .nan))
        _ = c.tick(now: Date(timeIntervalSince1970: 1e300))
    }
}
