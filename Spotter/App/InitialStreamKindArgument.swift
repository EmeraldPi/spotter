import Foundation
import SpotterModels

/// DEBUG-only: `-SpotterInitialStreamKind <broadcast|guide|name>` preselects the game page's tab.
enum InitialStreamKindArgument {
    static var value: MatchKind? {
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        guard let index = args.firstIndex(of: "-SpotterInitialStreamKind"), index + 1 < args.count else { return nil }
        return MatchKind(rawValue: args[index + 1])
        #else
        return nil
        #endif
    }
}
