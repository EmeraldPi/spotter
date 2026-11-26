import Testing
@testable import SpotterTV

/// The two DEBUG launch flags Phase 7D adds are presence-only pure parsers (D8). Offline: no process arguments are read.
@Suite struct TVLaunchArgumentTests {
    @Test func emptyLibraryFlagIsPresenceOnly() {
        #expect(TVEmptyLibraryArgument.isEnabled(in: ["-SpotterEmptyLibrary"]))
        #expect(TVEmptyLibraryArgument.isEnabled(in: ["-SpotterDemoContent", "-SpotterEmptyLibrary", "-SpotterInitialTab", "sources"]))
        #expect(TVEmptyLibraryArgument.isEnabled(in: []) == false)
        #expect(TVEmptyLibraryArgument.isEnabled(in: ["-SpotterEmptyLibraries"]) == false)
        #expect(TVEmptyLibraryArgument.isEnabled(in: ["SpotterEmptyLibrary"]) == false)
    }

    @Test func offlineScheduleFlagIsPresenceOnlyAndDemoContentWins() {
        #expect(TVOfflineScheduleArgument.isEnabled(in: ["-SpotterOfflineSchedule"]))
        #expect(TVOfflineScheduleArgument.isEnabled(in: ["-SpotterOfflineSchedule", "-SpotterInitialTab", "sources"]))
        #expect(TVOfflineScheduleArgument.isEnabled(in: []) == false)
        #expect(TVOfflineScheduleArgument.isEnabled(in: ["-SpotterOfflineScheduled"]) == false)
        // Demo content is its own mode: the flag is inert next to it, in either order.
        #expect(TVOfflineScheduleArgument.isEnabled(in: ["-SpotterDemoContent", "-SpotterOfflineSchedule"]) == false)
        #expect(TVOfflineScheduleArgument.isEnabled(in: ["-SpotterOfflineSchedule", "-SpotterDemoContent"]) == false)
    }
}
