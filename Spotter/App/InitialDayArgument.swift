import Foundation
import SpotterFeed

/// DEBUG-only: `-SpotterInitialDay <today|tomorrow>` picks the starting day on the Games screen.
enum InitialDayArgument {
    static var value: ScheduleDay? {
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        guard let index = args.firstIndex(of: "-SpotterInitialDay"), index + 1 < args.count else { return nil }
        switch args[index + 1] {
        case "today": return .today
        case "tomorrow": return .tomorrow
        default: return nil
        }
        #else
        return nil
        #endif
    }
}
