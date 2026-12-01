import Foundation

/// A hybrid logical timestamp: physical milliseconds, a counter for same-millisecond edits, and the writer.
/// Ordered lexicographically; the device UUID string is the final, deterministic tie-break.
public struct SyncStamp: Codable, Hashable, Sendable, Comparable {
    public var millis: Int64
    public var counter: UInt32
    public var device: DeviceID

    public init(millis: Int64, counter: UInt32, device: DeviceID) {
        self.millis = millis
        self.counter = counter
        self.device = device
    }

    private enum CodingKeys: String, CodingKey { case millis, counter, device }

    /// Rejects exactly the terminal stamp `(Int64.max, UInt32.max)`: the one value from which no greater
    /// stamp exists, so it is the only one unsafe to merge or observe. Every other stamp is totally ordered.
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let millis = try c.decode(Int64.self, forKey: .millis)
        let counter = try c.decode(UInt32.self, forKey: .counter)
        guard !(millis == .max && counter == .max) else {
            throw DecodingError.dataCorrupted(
                .init(codingPath: decoder.codingPath, debugDescription: "Terminal stamp is not accepted"))
        }
        self.init(millis: millis, counter: counter, device: try c.decode(DeviceID.self, forKey: .device))
    }

    public static func < (lhs: SyncStamp, rhs: SyncStamp) -> Bool {
        if lhs.millis != rhs.millis { return lhs.millis < rhs.millis }
        if lhs.counter != rhs.counter { return lhs.counter < rhs.counter }
        return lhs.device.rawValue.uuidString < rhs.device.rawValue.uuidString
    }
}
