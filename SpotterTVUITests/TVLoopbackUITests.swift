import XCTest

/// GATED Phase 7D loopback cases. They run only when `SPOTTER_LOOPBACK_M3U` names the exact credential-free fixture playlist;
/// otherwise they skip, and `test-tv.sh` excludes this whole class from the default run (reported NOT RUN, never green).
/// Each case runs in its OWN `xcodebuild` invocation after an agent-sim uninstall, so it starts on a fresh container and
/// asserts that precondition itself. Run by hand:
/// `TEST_RUNNER_SPOTTER_LOOPBACK_M3U=<fixture> xcodebuild test -scheme SpotterTVUI … -only-testing:SpotterTVUITests/TVLoopbackUITests/<method>`.
/// The app contains NO loopback literal: this runner is the only place that holds the fixture, and it compares the supplied
/// string to it BEFORE launching or building any argument (an absent value skips; a mismatch fails without printing it).
@MainActor final class TVLoopbackUITests: XCTestCase {
    private static let fixture = "http://127.0.0.1:8765/spotter-p7.m3u"
    private static let launchArguments = ["-SpotterOfflineSchedule", "-SpotterInitialTab", "sources"]

    override func setUp() async throws { continueAfterFailure = false }

    /// The validated fixture playlist URL, or a skip (absent) / failure (anything else).
    private func requireFixture() throws -> String {
        let value = ProcessInfo.processInfo.environment["SPOTTER_LOOPBACK_M3U"] ?? ""
        try XCTSkipIf(value.isEmpty, "SPOTTER_LOOPBACK_M3U not set: gated loopback case, not green")
        guard value == Self.fixture else {
            XCTFail("SPOTTER_LOOPBACK_M3U is not the permitted loopback fixture; refusing to launch")
            throw XCTSkip("refused")
        }
        return value
    }

    /// Production Sources + Keychain + cache + `LiveSourceLoading` (finding 1): a plain-HTTP M3U typed on the TV keyboard loads
    /// its one channel and is still listed after a terminate/relaunch on the same install (best-effort save/reopen).
    func testPlainHTTPPlaylistLoadsChannelsAndSurvivesRelaunch() throws {
        let url = try requireFixture()
        let app = TVUI.launchProduction(Self.launchArguments)
        XCTAssertTrue(app.staticTexts["No sources yet"].waitForExistence(timeout: 15), "fresh container expected: the library is not empty")
        XCTAssertTrue(TVUI.addPlaylist(app, url: url))
        let loaded = TVUI.sourceRowLabel(app, index: 0, containing: "1 channel", timeout: 30)
        XCTAssertTrue(loaded.contains("M3U") && loaded.contains("1 channel"), "the source row never showed one channel: '\(loaded)'")
        TVUI.attach(self, "loopback-sources-added")

        app.terminate()
        let relaunched = TVUI.launchProduction(Self.launchArguments)
        let reopened = TVUI.sourceRowLabel(relaunched, index: 0, containing: "1 channel", timeout: 20)
        XCTAssertTrue(reopened.contains("M3U") && reopened.contains("1 channel"), "the saved source was not listed after relaunch: '\(reopened)'")
        TVUI.attach(self, "loopback-sources-relaunched")
    }
}
