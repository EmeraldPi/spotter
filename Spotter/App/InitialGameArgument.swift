import Foundation

/// DEBUG-only: `-SpotterOpenGame <gameID>` pushes that game's page on launch.
enum InitialGameArgument {
    static var value: String? {
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        guard let index = args.firstIndex(of: "-SpotterOpenGame"), index + 1 < args.count else { return nil }
        return args[index + 1]
        #else
        return nil
        #endif
    }
}
