import Testing

@testable import Spotter

struct SyncDemoArgumentTests {
    #if DEBUG
    @Test func parsesEveryScenarioWithDemoContent() {
        for name in ["conflict", "unavailable", "quota", "off"] {
            let parsed = SyncDemoArgument.parse(["Spotter", "-SpotterDemoContent", "-SpotterSyncDemo", name])
            #expect(parsed?.rawValue == name)
        }
    }

    @Test func needsDemoContentAndAValidValue() {
        #expect(SyncDemoArgument.parse(["Spotter", "-SpotterSyncDemo", "conflict"]) == nil)
        #expect(SyncDemoArgument.parse(["Spotter", "-SpotterDemoContent", "-SpotterSyncDemo", "bogus"]) == nil)
        #expect(SyncDemoArgument.parse(["Spotter", "-SpotterDemoContent", "-SpotterSyncDemo"]) == nil)
        #expect(SyncDemoArgument.parse(["Spotter", "-SpotterDemoContent"]) == nil)
    }
    #else
    @Test func releaseAlwaysNil() {
        #expect(SyncDemoArgument.parse(["Spotter", "-SpotterDemoContent", "-SpotterSyncDemo", "conflict"]) == nil)
    }
    #endif
}
