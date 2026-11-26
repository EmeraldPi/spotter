import Foundation

/// DEBUG-only: `-SpotterOfflineSchedule` keeps every production store (real Sources, Keychain, cache, matching, live
/// playback runtime and validation) and swaps only the schedule store for an offline one, so a UI test never contacts
/// ESPN. Demo content wins: with `-SpotterDemoContent` the flag is inert. Release builds never enable it.
enum TVOfflineScheduleArgument {
    static let flag = "-SpotterOfflineSchedule"
    private static let demoFlag = "-SpotterDemoContent"

    static func isEnabled(in arguments: [String]) -> Bool {
        #if DEBUG
        arguments.contains(flag) && !arguments.contains(demoFlag)
        #else
        false
        #endif
    }

    static var isEnabled: Bool { isEnabled(in: ProcessInfo.processInfo.arguments) }
}
