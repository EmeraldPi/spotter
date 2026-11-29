import Foundation

/// DEBUG-only: `-SpotterPlaybackDemo <single|reconnecting|error|connection-limit|replacement|tracks|airplay-local|airplay-movable>`, together with
/// `-SpotterDemoContent`, opens the full-screen player on fake media. Release builds always yield nil.
enum InitialPlaybackArgument {
    static var value: PlaybackDemoScenario? { parse(ProcessInfo.processInfo.arguments) }

    static func parse(_ args: [String]) -> PlaybackDemoScenario? {
        #if DEBUG
        guard args.contains("-SpotterDemoContent"),
            let index = args.firstIndex(of: "-SpotterPlaybackDemo"), index + 1 < args.count
        else { return nil }
        return PlaybackDemoScenario(rawValue: args[index + 1])
        #else
        return nil
        #endif
    }
}
