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
