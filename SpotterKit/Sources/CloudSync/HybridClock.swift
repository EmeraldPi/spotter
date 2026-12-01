import Foundation

/// Issues strictly increasing stamps for one device, never below any stamp it has issued or observed.
///
/// The engine (Task 6 contract) must persist its last issued stamp after every tick and resume from it, so a
/// restart can never reissue a stamp.
///
/// The clock never emits the terminal stamp `(Int64.max, UInt32.max)`, which `SyncStamp` decoding rejects, so
/// everything it emits decodes. The wall clock saturates at `Int64.max - 1`; `observe` ignores only the terminal
/// stamp itself; at millis `Int64.max` (reached by rollover or by observing a valid stamp) the counter stops at
/// `UInt32.max - 1` (see `tick`). All arithmetic is overflow-checked; nothing traps.
public struct HybridClock: Sendable {
    public let device: DeviceID
    private var lastMillis: Int64
    private var lastCounter: UInt32

    public init(device: DeviceID, last: SyncStamp?) {
        self.device = device
        self.lastMillis = last?.millis ?? Int64.min
        self.lastCounter = last?.counter ?? 0
        // A terminal `last` cannot come from decoding (rejected) or from this clock; if one is passed in anyway,
        // resume just below it so the clock can never emit it.
        if lastMillis == .max && lastCounter == .max { lastCounter = .max - 1 }
    }

    public mutating func tick(now: Date) -> SyncStamp {
        let wall = Self.millis(of: now)
        if wall > lastMillis {
            lastMillis = wall
            lastCounter = 0
        } else {
            let (counter, counterOverflow) = lastCounter.addingReportingOverflow(1)
            let wouldBeTerminal = lastMillis == .max && counter == .max
            if !counterOverflow && !wouldBeTerminal {
                lastCounter = counter
            } else if counterOverflow && lastMillis < .max {
                // (Int64.max - 1, UInt32.max) rolls over to (Int64.max, 0).
                lastMillis += 1
                lastCounter = 0
            }
            // else: hold the last stamp, never emitting the terminal one. Unreachable in practice: it needs
            // 2^32 same-millisecond ticks after millis reached Int64.max (by rollover or by observing a peer's
            // valid stamp there; the wall clock saturates at Int64.max - 1).
        }
        return SyncStamp(millis: lastMillis, counter: lastCounter, device: device)
    }

    /// Ignores exactly the terminal stamp `(Int64.max, UInt32.max)` (decoding rejects it; nothing can follow it).
    /// Every other stamp, including valid rollover stamps `(Int64.max, 0...UInt32.max - 1)`, is observed.
    /// (Merges compare stamps directly and are unaffected.)
    public mutating func observe(_ stamp: SyncStamp) {
        guard !(stamp.millis == .max && stamp.counter == .max) else { return }
        if stamp.millis > lastMillis || (stamp.millis == lastMillis && stamp.counter > lastCounter) {
            lastMillis = stamp.millis
            lastCounter = stamp.counter
        }
    }

    /// Floor of the wall clock in milliseconds, saturating at `Int64.max - 1` (never `Int64.max`) instead of
    /// trapping on absurd, infinite or NaN dates.
    private static func millis(of date: Date) -> Int64 {
        let raw = (date.timeIntervalSince1970 * 1000).rounded(.down)
        if raw.isNaN { return 0 }
        if raw >= 9.2e18 { return Int64.max - 1 }
        if raw <= -9.2e18 { return Int64.min }
        return Int64(raw)
    }
}
