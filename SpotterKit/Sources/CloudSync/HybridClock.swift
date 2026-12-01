import Foundation

/// Issues strictly increasing stamps for one device, never below any stamp it has issued or observed.
public struct HybridClock: Sendable {
    public let device: DeviceID
    private var lastMillis: Int64
    private var lastCounter: UInt32

    public init(device: DeviceID, last: SyncStamp?) {
        self.device = device
        if let last, last.millis <= SyncStamp.maxSupportedMillis {
            self.lastMillis = last.millis
            self.lastCounter = last.counter
        } else {
            self.lastMillis = Int64.min
            self.lastCounter = 0
        }
    }

    public mutating func tick(now: Date) -> SyncStamp {
        let raw = (now.timeIntervalSince1970 * 1000).rounded(.down)
        let wall = raw.isNaN ? 0 : Int64(min(max(raw, 0), Double(SyncStamp.maxSupportedMillis)))
        if wall > lastMillis {
            lastMillis = wall
            lastCounter = 0
        } else if lastCounter == .max {
            lastMillis += 1
            lastCounter = 0
        } else {
            lastCounter += 1
        }
        return SyncStamp(millis: lastMillis, counter: lastCounter, device: device)
    }

    public mutating func observe(_ stamp: SyncStamp) {
        guard stamp.millis <= SyncStamp.maxSupportedMillis else { return }
        if stamp.millis > lastMillis || (stamp.millis == lastMillis && stamp.counter > lastCounter) {
            lastMillis = stamp.millis
            lastCounter = stamp.counter
        }
    }
}
