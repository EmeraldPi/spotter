import XCTest

/// GATED surface spike (Phase 7 Task 6). Runs only when `SPOTTER_SPIKE_URL` names the exact credential-free loopback
/// fixture; otherwise it skips, and `test-tv.sh` excludes it from the default run (reported as NOT RUN, never green).
/// Run by hand: `TEST_RUNNER_SPOTTER_SPIKE_URL=http://127.0.0.1:8765/live.m3u8 xcodebuild test -scheme SpotterTVUI …
/// -only-testing:SpotterTVUITests/TVSpikeUITests`.
final class TVSpikeUITests: XCTestCase {
    private static let fixture = "http://127.0.0.1:8765/live.m3u8"

    func testLoopbackStreamPlaysWithAudio() throws {
        let value = ProcessInfo.processInfo.environment["SPOTTER_SPIKE_URL"] ?? ""
        try XCTSkipIf(value.isEmpty, "SPOTTER_SPIKE_URL not set: gated spike, not green")
        let url = value
        // Validate BEFORE the value can reach launch arguments or logs (review A1).
        guard url == Self.fixture else {
            XCTFail("SPOTTER_SPIKE_URL is not the permitted loopback fixture; refusing to launch")
            return
        }
        let app = XCUIApplication()
        app.launchArguments = ["-SpotterSurfaceSpike", url]
        app.launch()
        let status = app.staticTexts["spike-status-0"]
        XCTAssertTrue(status.waitForExistence(timeout: 20))
        // Current state, not history: "failed · … seen: …playing…" must not pass.
        let deadline = Date().addingTimeInterval(30)
        var label = status.label
        while !Self.isHealthy(label) && Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.5))
            label = status.label
        }
        XCTAssertTrue(Self.isHealthy(label), "not playing/primary/audio ok: \(label)")
        attach("spike-a-1")
        RunLoop.current.run(until: Date().addingTimeInterval(2))
        let second = status.label
        XCTAssertTrue(Self.isHealthy(second), "second capture not playing/primary/audio ok: \(second)")
        attach("spike-a-2")
        XCTAssertEqual(app.state, .runningForeground, "the same launch must still be foreground at the second capture")
    }

    /// GATED (Task 9, non-gating evidence): FOUR engine instances on the one loopback fixture, one per Multiview tile.
    /// "Four engine instances on one synthetic HLS feed on the simulator": not four independent provider streams, not
    /// hardware decode, not sustained performance, not audible HDMI output. Skips without the fixture URL, like the
    /// single-surface case, and is excluded from the default run.
    func testFourLoopbackTilesPlay() throws {
        let url = ProcessInfo.processInfo.environment["SPOTTER_SPIKE_URL"] ?? ""
        try XCTSkipIf(url.isEmpty, "SPOTTER_SPIKE_URL not set: gated spike, not green")
        guard url == Self.fixture else {
            XCTFail("SPOTTER_SPIKE_URL is not the permitted loopback fixture; refusing to launch")
            return
        }
        let app = XCUIApplication()
        app.launchArguments = ["-SpotterSurfaceSpike", url, "-SpotterSurfaceSpikeTiles", "4"]
        app.launch()
        let statuses = (0..<4).map { app.staticTexts["spike-status-\($0)"] }
        for (index, status) in statuses.enumerated() {
            XCTAssertTrue(status.waitForExistence(timeout: 30), "spike-status-\(index) never appeared")
        }
        let deadline = Date().addingTimeInterval(30)
        var labels = statuses.map { $0.label }
        while !Self.fourAreHealthy(labels) && Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.5))
            labels = statuses.map { $0.label }
        }
        XCTAssertTrue(Self.fourAreHealthy(labels), "not four playing / one primary + three secondary / audio ok: \(labels)")
        attach("four-a-1")
        RunLoop.current.run(until: Date().addingTimeInterval(2))
        let second = statuses.map { $0.label }
        XCTAssertTrue(Self.fourAreHealthy(second), "second capture: not four playing / one primary + three secondary: \(second)")
        attach("four-a-2")
        XCTAssertEqual(app.state, .runningForeground, "the same launch must still be foreground at the second capture")
    }

    /// All four CURRENT states are `playing`, exactly one role is `primary` and the other three `secondary`, no audio failure.
    static func fourAreHealthy(_ labels: [String]) -> Bool {
        guard labels.count == 4 else { return false }
        let parts = labels.map { $0.components(separatedBy: " · ") }
        guard parts.allSatisfy({ $0.count >= 3 && $0[0] == "playing" && $0[2] == "audio ok" }) else { return false }
        let roles = parts.map { $0[1] }
        return roles.filter { $0 == "primary" }.count == 1 && roles.filter { $0 == "secondary" }.count == 3
    }

    /// The CURRENT state field (first segment) is `playing`, the role is `primary`, and audio reports no activation error.
    static func isHealthy(_ label: String) -> Bool {
        let parts = label.components(separatedBy: " · ")
        guard parts.count >= 3 else { return false }
        return parts[0] == "playing" && parts[1] == "primary" && parts[2] == "audio ok"
    }

    private func attach(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
