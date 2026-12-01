import Foundation

/// An explicit deletion marker. Absence is never deletion; only a tombstone deletes.
public struct Tombstone<ID: Codable & Hashable & Sendable>: Codable, Hashable, Sendable {
    public var id: ID
    public var stamp: SyncStamp

    public init(id: ID, stamp: SyncStamp) {
        self.id = id
        self.stamp = stamp
    }
}
