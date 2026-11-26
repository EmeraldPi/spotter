import Foundation

/// DEBUG-only: `-SpotterEmptyLibrary` (with `-SpotterDemoContent`) starts the demo with an empty source library, so the
/// Sources empty state and the add flow can be driven. Release builds compile the literal out and never enable it.
enum TVEmptyLibraryArgument {
    static let flag = "-SpotterEmptyLibrary"

    /// Presence only. The demo flag is checked by the app wiring (demo is the only mode that reads this).
    static func isEnabled(in arguments: [String]) -> Bool {
        #if DEBUG
        arguments.contains(flag)
        #else
        false
        #endif
    }

    static var isEnabled: Bool { isEnabled(in: ProcessInfo.processInfo.arguments) }
}
