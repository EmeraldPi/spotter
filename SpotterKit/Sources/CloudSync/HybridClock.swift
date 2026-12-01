import Foundation

/// Issues strictly increasing stamps for one device, never below any stamp it has issued or observed.
///
/// The engine (Task 6 contract) must persist its last issued stamp after every tick and resume from it, so a
/// restart can never reissue a stamp.
///
/// Millis spans the full `Int64` range and all arithmetic is overflow-checked, so any decodable stamp can be
/// observed. `SyncStamp` decoding rejects the single terminal stamp `(Int64.max, UInt32.max)`, so ticking never
/// honestly reaches it (that needs 2^32 same-millisecond ticks or a year-292-million wall clock). If it were
/// ever reached the clock would hold rather than trap; this is unreachable in practice.
public struct HybridClock: Sendable {
    public let device: DeviceID
    private var lastMillis: Int64
    private var lastCounter: UInt32

    public init(device: DeviceID, last: SyncStamp?) {
        self.device = device
        self.lastMillis = last?.millis ?? Int64.min
        self.lastCounter = last?.counter ?? 0
    }

    public mutating func tick(now: Date) -> SyncStamp {
        let wall = Self.millis(of: now)
        if wall > lastMillis {
            lastMillis = wall
            lastCounter = 0
        } else {
            let (counter, counterOverflow) = lastCounter.addingReportingOverflow(1)
            if !counterOverflow {
                lastCounter = counter
            } else {
                let (millis, millisOverflow) = lastMillis.addingReportingOverflow(1)
                if !millisOverflow {
                    lastMillis = millis
                    lastCounter = 0
                }
                // else: terminal saturation (see type docs); hold.
            }
        }
        return SyncStamp(millis: lastMillis, counter: lastCounter, device: device)
    }

    public mutating func observe(_ stamp: SyncStamp) {
        if stamp.millis > lastMillis || (stamp.millis == lastMillis && stamp.counter > lastCounter) {
            lastMillis = stamp.millis
            lastCounter = stamp.counter
        }
    }

    /// Floor of the wall clock in milliseconds, saturating instead of trapping on absurd or NaN dates.
    private static func millis(of date: Date) -> Int64 {
        let raw = (date.timeIntervalSince1970 * 1000).rounded(.down)
        if raw.isNaN { return 0 }
        if raw >= 9.2e18 { return Int64.max }
        if raw <= -9.2e18 { return Int64.min }
        return Int64(raw)
    }
}
