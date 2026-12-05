import Foundation

/// Deterministic, total resolution when two writes carry the SAME stamp but different payloads.
///
/// Only the canonical `SyncCoding` bytes are compared; nothing is decoded here. The greater byte string wins,
/// an unencodable payload sorts below any encodable one, and identical bytes keep the left value (they are
/// wire-identical: the canonical, truncating decode equalizes any sub-precision difference, such as Dates
/// inside one millisecond, on the next round trip). Same-device stamp reissue is prevented upstream by the
/// engine persisting its last stamp after every tick (Task 6 contract).
enum SyncTieBreak {
    static func resolve<T: Encodable>(_ a: T, _ b: T) -> T {
        let ea = try? SyncCoding.encode(a)
        let eb = try? SyncCoding.encode(b)
        switch (ea, eb) {
        case (nil, nil), (_?, nil): return a
        case (nil, _?): return b
        case let (x?, y?): return y.lexicographicallyPrecedes(x) || x == y ? a : b
        }
    }
}
