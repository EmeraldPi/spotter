import Testing
@testable import Spotter

@MainActor @Suite struct InitialPhase5ArgumentTests {
    private let demo = "-SpotterDemoContent"

    @Test func parsesEveryScenarioInDemoMode() {
        let expected: [(String, Phase5DemoScenario)] = [
            ("search", .search), ("prefill", .prefill), ("search-empty", .searchEmpty),
            ("search-large", .searchLarge), ("settings", .settings), ("favorites", .favorites),
            ("hidden", .hidden), ("order", .order), ("appearance-light", .appearanceLight),
            ("appearance-dark", .appearanceDark), ("about", .about), ("license", .license),
        ]
        #expect(expected.count == Phase5DemoScenario.allCases.count)
        for (value, scenario) in expected {
            #expect(InitialPhase5Argument.parse([demo, "-SpotterPhase5Demo", value]) == scenario)
        }
    }

    @Test func requiresDemoContent() {
        for scenario in Phase5DemoScenario.allCases {
            #expect(InitialPhase5Argument.parse(["-SpotterPhase5Demo", scenario.rawValue]) == nil)
        }
    }

    @Test func rejectsMissingOrUnknownValues() {
        #expect(InitialPhase5Argument.parse([demo, "-SpotterPhase5Demo"]) == nil)
        #expect(InitialPhase5Argument.parse([demo, "-SpotterPhase5Demo", "bogus"]) == nil)
        #expect(InitialPhase5Argument.parse([demo, "-SpotterPhase5Demo", "https://x.invalid/a.ts"]) == nil)
        #expect(InitialPhase5Argument.parse([demo, "-SpotterPhase5Demo", "Search"]) == nil)
        #expect(InitialPhase5Argument.parse([demo]) == nil)
        #expect(InitialPhase5Argument.parse([]) == nil)
    }

    @Test func processValueIsNilInTheTestHost() {
        // The hosted test process is not launched with the flag.
        #expect(InitialPhase5Argument.value == nil)
    }
}
