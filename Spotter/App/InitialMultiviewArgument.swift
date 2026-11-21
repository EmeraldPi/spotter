import Foundation

/// DEBUG-only: `-SpotterMultiviewDemo <two|four|focus|connection-limit|replacement|swap>`, together with `-SpotterDemoContent`,
/// seeds Multiview with fake streams. Without it `-SpotterInitialTab multiview` shows the genuine empty state.
enum InitialMultiviewArgument {
    static var value: MultiviewDemoScenario? { parse(ProcessInfo.processInfo.arguments) }

    static func parse(_ args: [String]) -> MultiviewDemoScenario? {
        #if DEBUG
        guard args.contains("-SpotterDemoContent"),
            let index = args.firstIndex(of: "-SpotterMultiviewDemo"), index + 1 < args.count
        else { return nil }
        return MultiviewDemoScenario(rawValue: args[index + 1])
        #else
        return nil
        #endif
    }
}
