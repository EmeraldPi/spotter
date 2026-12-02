import Foundation

/// DEBUG-only: `-SpotterSyncDemo <conflict|unavailable|quota|off>`, together with `-SpotterDemoContent`, shows a
/// fixed sync state in Settings. Release builds always yield nil and contain neither flag literal.
enum SyncDemoArgument {
    enum Scenario: String, CaseIterable, Sendable {
        case conflict
        case unavailable
        case quota
        case off
    }

    static var value: Scenario? { parse(ProcessInfo.processInfo.arguments) }

    static func parse(_ args: [String]) -> Scenario? {
        #if DEBUG
        guard args.contains("-SpotterDemoContent"),
            let index = args.firstIndex(of: "-SpotterSyncDemo"), index + 1 < args.count
        else { return nil }
        return Scenario(rawValue: args[index + 1])
        #else
        return nil
        #endif
    }
}
