import Foundation

/// Deterministic resolution when two writes carry the SAME stamp but different payloads (for example two
/// clocks resumed from one checkpoint under one device ID, or a corrupt wire value). The payload with the
/// lexicographically greater canonical encoding wins. If the encodings are identical (values that differ
/// only below the wire's precision, such as Dates inside one millisecond) the canonical decoded form is
/// returned, so the result never depends on argument order.
enum SyncTieBreak {
    static func resolve<T: Codable & Equatable>(_ a: T, _ b: T) -> T {
        if a == b { return a }
        guard let ea = try? SyncCoding.encode(a), let eb = try? SyncCoding.encode(b) else { return a }
        if ea == eb { return (try? SyncCoding.decode(T.self, from: ea)) ?? a }
        return eb.lexicographicallyPrecedes(ea) ? a : b
    }
}
