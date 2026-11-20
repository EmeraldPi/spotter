import Foundation

/// DEBUG-only: `-SpotterDemoContent` runs the app on `PreviewData` stores, with no loading and no network.
enum DemoContentArgument {
    static var isEnabled: Bool {
        #if DEBUG
        ProcessInfo.processInfo.arguments.contains("-SpotterDemoContent")
        #else
        false
        #endif
    }
}
