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

    /// A loopback socket that accepts and never answers (held by the fixture runner), so a check stays pending deterministically.
    private static let heldFixture = "http://127.0.0.1:8766/held.m3u"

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

    /// Finding 4: one installation, real everything. Add the plain-HTTP playlist on the TV keyboard, terminate and relaunch
    /// WITHOUT uninstall (so playback resolves a persisted channel, not an in-memory result), open the real Search tab, type
    /// "Loopback" into the real field, select exactly "Loopback Sports HD" → `SearchPlaybackEntry` → `coordinator.play` → the
    /// real `PlaybackDriver` validation (restrict → lookup → reconcile) → `AetherPlaybackEngine` → `TVPlayerView`. Schedule
    /// traffic is offline. The video itself is judged off-test (two exported full-resolution screenshots, luma gate).
    func testLoopbackSourceToPlayerJoinsValidation() throws {
        let url = try requireFixture()
        let app = TVUI.launchProduction(Self.launchArguments)
        XCTAssertTrue(app.staticTexts["No sources yet"].waitForExistence(timeout: 15), "fresh container expected: the library is not empty")
        XCTAssertTrue(TVUI.addPlaylist(app, url: url))
        let added = TVUI.sourceRowLabel(app, index: 0, containing: "1 channel", timeout: 30)
        XCTAssertTrue(added.contains("1 channel"), "production Add did not report one channel: '\(added)'")
        let sourceName = try XCTUnwrap(added.components(separatedBy: ", ").first, "no source name in '\(added)'")

        // Persistence joined to playback: relaunch on the same install and wait for the LOADED saved row.
        app.terminate()
        let relaunched = TVUI.launchProduction(Self.launchArguments)
        let saved = TVUI.sourceRowLabel(relaunched, index: 0, containing: "1 channel", timeout: 20)
        XCTAssertTrue(saved.hasPrefix(sourceName) && saved.contains("1 channel"), "the saved source did not reload: '\(saved)'")

        XCTAssertTrue(TVUI.openTab(relaunched, "Search"), "the Search tab never took focus")
        XCTAssertTrue(TVUI.typeIntoSearch(self, relaunched, "Loopback"))
        let field = TVUI.searchField(relaunched)
        XCTAssertEqual(field.value as? String, "Loopback", "the field does not hold the typed query")
        let rows = TVUI.elements(relaunched, identifierPrefix: "search-channel.")
        XCTAssertTrue(TVUI.element(relaunched, "search-channel.0").waitForExistence(timeout: 10), "no channel result")
        XCTAssertEqual(rows.count, 1, "expected exactly one channel result")
        let rowLabel = TVUI.element(relaunched, "search-channel.0").label
        XCTAssertTrue(rowLabel.hasPrefix("Loopback Sports HD"), "wrong channel: '\(rowLabel)'")
        XCTAssertTrue(rowLabel.hasSuffix(sourceName), "the result is not from the added source: '\(rowLabel)'")
        XCTAssertNotNil(TVUI.focus(in: relaunched, groups: [(.down, 12), (.up, 12)]) {
            _ in TVUI.focusedRow(relaunched, prefix: "search-channel.")?.identifier == "search-channel.0"
        }, "the channel row never took focus")
        TVUI.attach(self, "joined-search-result")
        TVUI.press(.select)

        let player = TVUI.element(relaunched, "tv-player")
        XCTAssertTrue(player.waitForExistence(timeout: 15), "the player did not appear")
        // Before the chrome fades (4 s): the title is the selected channel, and the status is not a failure.
        let title = player.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Loopback Sports HD")).firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 3), "the player does not show 'Loopback Sports HD'")
        XCTAssertEqual(relaunched.buttons["Pause"].value as? String, "Playing", "intent is not playing (wantsToPlay)")
        XCTAssertFalse(relaunched.buttons["Retry"].exists, "the player shows a failure")
        TVUI.attach(self, "joined-player-controls")

        // Past the fade, no remote input: two full-screen captures 1.5 s apart, still the same foreground launch.
        RunLoop.current.run(until: Date().addingTimeInterval(6))
        XCTAssertEqual(relaunched.state, .runningForeground, "not foreground at the first capture")
        TVUI.attach(self, "joined-1")
        RunLoop.current.run(until: Date().addingTimeInterval(1.5))
        XCTAssertEqual(relaunched.state, .runningForeground, "not foreground at the second capture")
        TVUI.attach(self, "joined-2")
        XCTAssertTrue(player.exists, "the player was dismissed")
        XCTAssertFalse(relaunched.buttons["Retry"].exists, "the player failed during playback")

        TVUI.press(.menu)
        let gone = NSPredicate(format: "exists == false")
        expectation(for: gone, evaluatedWith: player)
        waitForExpectations(timeout: 5)
        let deadline = Date().addingTimeInterval(5)
        while TVUI.focusedRow(relaunched, prefix: "search-channel.")?.label != rowLabel && Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.3))
        }
        TVUI.attach(self, "joined-after-menu")
        TVUI.attachTree(self, relaunched, "joined-after-menu-tree")
        XCTAssertEqual(TVUI.focusedRow(relaunched, prefix: "search-channel.")?.label, rowLabel, "Menu did not return focus to the selected row")
        TVUI.attach(self, "joined-returned")
    }

    /// Q7 / review addendum P2 (2): while a source check is HELD (no response, no timing race), the progress state shows, Cancel
    /// stays enabled and focusable, selecting it closes the editor, and nothing is saved. Gated: needs the held socket.
    func testCancelDuringAHeldCheckClosesTheEditorAndSavesNothing() throws {
        let value = ProcessInfo.processInfo.environment["SPOTTER_LOOPBACK_HELD"] ?? ""
        try XCTSkipIf(value.isEmpty, "SPOTTER_LOOPBACK_HELD not set: gated loopback case, not green")
        guard value == Self.heldFixture else {
            XCTFail("SPOTTER_LOOPBACK_HELD is not the permitted held fixture; refusing to launch")
            throw XCTSkip("refused")
        }
        let app = TVUI.launchProduction(Self.launchArguments)
        XCTAssertTrue(app.staticTexts["No sources yet"].waitForExistence(timeout: 15), "fresh container expected")
        XCTAssertTrue(TVUI.typePlaylistURL(app, value))
        XCTAssertNotNil(TVUI.focusElement(app, identifier: "source-editor-add", groups: [(.down, 8), (.up, 8)]), "Add unreachable")
        TVUI.press(.select)
        // The check is pending: Add is disabled (submitting) and a progress indicator shows.
        let deadline = Date().addingTimeInterval(10)
        while TVUI.element(app, "source-editor-add").isEnabled && Date() < deadline { RunLoop.current.run(until: Date().addingTimeInterval(0.3)) }
        XCTAssertFalse(TVUI.element(app, "source-editor-add").isEnabled, "the check did not start (Add still enabled)")
        let progress = app.descendants(matching: .any).matching(
            NSPredicate(format: "label BEGINSWITH 'Connecting' OR label BEGINSWITH 'Waiting for the provider'")).firstMatch
        XCTAssertTrue(progress.waitForExistence(timeout: 5), "no progress state while the check is held")
        TVUI.attach(self, "held-check-progress")
        let cancel = TVUI.element(app, "source-editor-cancel")
        XCTAssertTrue(cancel.isEnabled, "Cancel must stay enabled during a check")
        XCTAssertNotNil(TVUI.focusElement(app, identifier: "source-editor-cancel", groups: [(.down, 8), (.up, 8)]), "Cancel unreachable while held")
        TVUI.press(.select)
        let gone = NSPredicate(format: "exists == false")
        expectation(for: gone, evaluatedWith: cancel)
        waitForExpectations(timeout: 10)
        XCTAssertTrue(app.staticTexts["No sources yet"].waitForExistence(timeout: 5), "a source was saved")
        XCTAssertEqual(TVUI.elements(app, identifierPrefix: "source-row.").count, 0)
    }
}
