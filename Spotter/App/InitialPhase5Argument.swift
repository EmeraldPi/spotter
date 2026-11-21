import Foundation

/// DEBUG-only: `-SpotterPhase5Demo <case>`, together with `-SpotterDemoContent`, starts a Phase 5 demo scene.
/// Release builds always yield nil and contain neither flag literal.
enum InitialPhase5Argument {
    static var value: Phase5DemoScenario? { parse(ProcessInfo.processInfo.arguments) }

    static func parse(_ args: [String]) -> Phase5DemoScenario? {
        #if DEBUG
        guard args.contains("-SpotterDemoContent"),
            let index = args.firstIndex(of: "-SpotterPhase5Demo"), index + 1 < args.count
        else { return nil }
        return Phase5DemoScenario(rawValue: args[index + 1])
        #else
        return nil
        #endif
    }
}
