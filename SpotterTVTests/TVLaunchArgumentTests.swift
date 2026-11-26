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

    /// `-SpotterNoLogos` (demo only) keeps every game, team, date and score and removes only the two ESPN logo URLs, so a UI
    /// run cannot request them. Demo channels carry no logo URL either.
    @Test func noLogosFlagIsPresenceOnlyAndStripsOnlyLogos() {
        #expect(TVNoLogosArgument.isEnabled(in: ["-SpotterDemoContent", "-SpotterNoLogos"]))
        #expect(TVNoLogosArgument.isEnabled(in: []) == false)
        #expect(TVNoLogosArgument.isEnabled(in: ["-SpotterNoLogosPlease"]) == false)

        let original = PreviewData.games
        #expect(original.contains { $0.away.logoURL != nil || $0.home.logoURL != nil }, "the fixture must have logos to strip")
        let stripped = original.map(TVNoLogosArgument.withoutLogos)
        #expect(stripped.count == original.count)
        for (before, after) in zip(original, stripped) {
            #expect(after.id == before.id && after.name == before.name && after.startDate == before.startDate)
            #expect(after.away.score == before.away.score && after.home.score == before.home.score)
            #expect(after.away.displayName == before.away.displayName && after.home.key == before.home.key)
            #expect(after.away.logoURL == nil && after.away.logoDarkURL == nil)
            #expect(after.home.logoURL == nil && after.home.logoDarkURL == nil)
        }
        #expect(PreviewData.demoContent.flatMap(\.channels).allSatisfy { $0.logoURL == nil })
    }
}
