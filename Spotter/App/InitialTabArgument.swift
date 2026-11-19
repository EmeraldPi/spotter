import Foundation

/// DEBUG-only: `-SpotterInitialTab <games|multiview|sources|settings|search>` picks the starting tab.
enum InitialTabArgument {
    static var value: AppTab? {
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        guard let index = args.firstIndex(of: "-SpotterInitialTab"), index + 1 < args.count else { return nil }
        switch args[index + 1] {
        case "games": return .games
        case "multiview": return .multiview
        case "sources": return .sources
        case "settings": return .settings
        case "search": return .search
        default: return nil
        }
        #else
        return nil
        #endif
    }
}
