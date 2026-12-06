import Foundation

/// DEBUG-only: `-SpotterKVSSeedOnce` writes the current local snapshot to the cloud key-value store for keys
/// with no known content, bypassing the initial-sync gate, then asks the system to sync. Hypothesis probe for
/// the stuck first handshake (bootstrap deadlock vs. dead channel). Release builds always yield false and
/// contain no flag literal.
enum KVSSeedOnceFlag {
    static var isSet: Bool { parse(ProcessInfo.processInfo.arguments) }

    static func parse(_ args: [String]) -> Bool {
        #if DEBUG
        return args.contains("-SpotterKVSSeedOnce")
        #else
        return false
        #endif
    }
}
