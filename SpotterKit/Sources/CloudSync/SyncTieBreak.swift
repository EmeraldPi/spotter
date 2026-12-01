import Foundation

/// Deterministic resolution when two writes carry the SAME stamp but different payloads (for example two
/// clocks resumed from one checkpoint under one device ID, or a hostile/corrupt wire value). The payload
/// with the lexicographically greater canonical encoding wins, so merge stays commutative.
enum SyncTieBreak {
    static func prefers<T: Encodable>(_ candidate: T, over current: T) -> Bool {
        let a = (try? SyncCoding.encode(candidate)) ?? Data()
        let b = (try? SyncCoding.encode(current)) ?? Data()
        return b.lexicographicallyPrecedes(a)
    }
}
