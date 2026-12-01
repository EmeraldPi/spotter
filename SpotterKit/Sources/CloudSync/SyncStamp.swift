import Foundation

/// A hybrid logical timestamp: physical milliseconds, a counter for same-millisecond edits, and the writer.
/// Ordered lexicographically; the device UUID string is the final, deterministic tie-break.
public struct SyncStamp: Codable, Hashable, Sendable, Comparable {
    /// Largest physical time a clock will accept or issue (year 9999). Larger wire stamps are still ordered
    /// and merged, but a clock ignores them, so ticking can never overflow.
    public static let maxSupportedMillis: Int64 = 253_402_300_799_999

    public var millis: Int64
    public var counter: UInt32
    public var device: DeviceID

    public init(millis: Int64, counter: UInt32, device: DeviceID) {
        self.millis = millis
        self.counter = counter
        self.device = device
    }

    public static func < (lhs: SyncStamp, rhs: SyncStamp) -> Bool {
        if lhs.millis != rhs.millis { return lhs.millis < rhs.millis }
        if lhs.counter != rhs.counter { return lhs.counter < rhs.counter }
        return lhs.device.rawValue.uuidString < rhs.device.rawValue.uuidString
    }
}
