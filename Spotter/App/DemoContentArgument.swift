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

    /// DEBUG-only: `-SpotterUnitTestHost` makes the hosting app render nothing and start nothing.
    static var isUnitTestHost: Bool {
        #if DEBUG
        ProcessInfo.processInfo.arguments.contains("-SpotterUnitTestHost")
        #else
        false
        #endif
    }
}
