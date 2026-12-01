import Foundation

/// A last-writer-wins register. The higher stamp wins; stamps are totally ordered, so merge is
/// commutative, associative and idempotent.
public struct LWWRegister<Value: Codable & Sendable & Equatable>: Codable, Sendable, Equatable {
    public var value: Value
    public var stamp: SyncStamp

    public init(value: Value, stamp: SyncStamp) {
        self.value = value
        self.stamp = stamp
    }

    public func merged(with other: LWWRegister) -> LWWRegister {
        if other.stamp != stamp { return other.stamp > stamp ? other : self }
        return LWWRegister(value: SyncTieBreak.resolve(value, other.value), stamp: stamp)
    }
}
