import XCTest

/// The single player on the agent TV: presentation, Menu dismissal, chrome fade and the remote Play/Pause button.
/// Every wait is bounded. The fade is 4 s (`AutoHidingVisibility` default); waits straddle it with margin.
@MainActor final class TVPlayerUITests: XCTestCase {
    override func setUp() async throws { continueAfterFailure = false }

    private func element(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any)[identifier]
    }

    private func waitForGone(_ element: XCUIElement, timeout: TimeInterval, _ message: String) {
        let deadline = Date().addingTimeInterval(timeout)
        while element.exists && Date() < deadline { RunLoop.current.run(until: Date().addingTimeInterval(0.25)) }
        XCTAssertFalse(element.exists, message)
    }

    private func wait(_ seconds: TimeInterval) { RunLoop.current.run(until: Date().addingTimeInterval(seconds)) }

    private func launchPlayer(_ extra: [String] = []) -> XCUIApplication {
        let app = TVUI.launch(extra + ["-SpotterPlaybackDemo", "single"])
        XCTAssertTrue(element(app, "tv-player").waitForExistence(timeout: 10), "the player did not appear")
        return app
    }

    /// Number of focused elements inside the tab bar (must stay zero while the player is up).
    private func tabBarFocusCount(_ app: XCUIApplication) -> Int {
        app.tabBars.descendants(matching: .any).matching(NSPredicate(format: "hasFocus == true")).count
    }

    /// Positive containment: focus sits on the `tv-player` container or on a descendant of it (never elsewhere).
    private func playerHoldsFocus(_ app: XCUIApplication) -> Bool {
        let player = element(app, "tv-player")
        guard player.exists else { return false }
        if player.hasFocus { return true }
        return player.descendants(matching: .any).matching(NSPredicate(format: "hasFocus == true")).count > 0
    }

    func testMenuClosesThePlayer() throws {
        // Forced light root: the player stays dark over it and the root is light again after Menu.
        let app = launchPlayer(["-SpotterPhase5Demo", "appearance-light"])
        TVUI.attach(self, "testMenuClosesThePlayer-player-over-forced-light")
        TVUI.press(.menu)
        waitForGone(element(app, "tv-player"), timeout: 3, "Menu did not dismiss the player")
        XCTAssertTrue(app.tabBars.buttons["Games"].waitForExistence(timeout: 5))
        wait(1)
        TVUI.attach(self, "testMenuClosesThePlayer-after-close-forced-light")
    }

    func testMenuReturnsFocusToTheOpener() throws {
        // Not a playback-demo launch: the player is opened from the game page's Watch button.
        let app = TVUI.launch(["-SpotterOpenGame", TVUI.liveGameID])
        XCTAssertTrue(TVUI.focused(in: app).label.hasPrefix("Watch, "), "Watch did not start focused")
        TVUI.press(.select)
        XCTAssertTrue(element(app, "tv-player").waitForExistence(timeout: 5), "Watch did not open the player")
        TVUI.press(.menu)
        waitForGone(element(app, "tv-player"), timeout: 3, "Menu did not dismiss the player")
        let deadline = Date().addingTimeInterval(5)
        while !(TVUI.focusedLabelOrEmpty(in: app)).hasPrefix("Watch, ") && Date() < deadline { wait(0.3) }
        XCTAssertTrue(TVUI.focusedLabelOrEmpty(in: app).hasPrefix("Watch, "), "focus did not return to Watch")
        TVUI.attach(self, "testMenuReturnsFocusToTheOpener-returned")
    }

    func testMenuFromStreamInfoReturnsToThePlayer() throws {
        let app = launchPlayer()
        XCTAssertTrue(app.buttons["Stream information"].waitForExistence(timeout: 5))
        // Walk to the opener control with bounded presses (reading focus without failing on a transient gap).
        var trail: [String] = [TVUI.focusedLabelOrEmpty(in: app)]
        for button in [XCUIRemote.Button.up, .right, .right, .up, .right] where trail.last != "Stream information" {
            TVUI.press(button)
            trail.append(TVUI.focusedLabelOrEmpty(in: app))
        }
        XCTAssertEqual(trail.last, "Stream information", "Stream information never took focus; trail \(trail)")
        TVUI.press(.select)
        let channel = app.staticTexts["Channel"]
        XCTAssertTrue(channel.waitForExistence(timeout: 5), "the stream information sheet did not open")
        // Hold the sheet open PAST the 4 s chrome fade: its presenter must not live in the faded controls.
        wait(6)
        XCTAssertTrue(channel.exists, "the sheet closed itself when the controls faded")
        TVUI.attach(self, "testMenuFromStreamInfoReturnsToThePlayer-sheet-after-fade")
        TVUI.press(.menu)
        waitForGone(channel, timeout: 3, "Menu did not dismiss the stream information sheet")
        // The same player is still up, with fresh controls and focus on one of them (not on the tab bar).
        XCTAssertTrue(element(app, "tv-player").exists, "the player went away with the sheet")
        XCTAssertTrue(app.buttons["Close player"].waitForExistence(timeout: 3), "the controls did not come back")
        XCTAssertEqual(tabBarFocusCount(app), 0)
        let controlLabels = ["Close player", "Stream information", "Add to Multiview", "Pause", "Play", "Mute", "Unmute", "Try next stream"]
        let returned = TVUI.focused(in: app).label
        XCTAssertTrue(controlLabels.contains(returned), "focus returned to '\(returned)', not a player control")
        // A fresh quiet window: still there 3 s after the return (the old deadline had long passed).
        wait(3)
        XCTAssertTrue(app.buttons["Close player"].exists, "the chrome had no fresh quiet window after the sheet")
        TVUI.attach(self, "testMenuFromStreamInfoReturnsToThePlayer-returned")
    }

    func testArrowsCannotReachTabsUnderThePlayer() throws {
        let app = launchPlayer()
        XCTAssertTrue(app.buttons["Close player"].waitForExistence(timeout: 5))
        // Shown: the controls take directional navigation, but never the tab bar behind the cover.
        for button in [XCUIRemote.Button.up, .down, .left, .right] {
            for _ in 0..<4 {
                TVUI.press(button)
                XCTAssertEqual(tabBarFocusCount(app), 0, "\(button) moved focus to the tab bar while controls were shown")
                XCTAssertTrue(playerHoldsFocus(app), "\(button) moved focus outside the player while controls were shown")
            }
        }
        // Hidden: after the fade the player root alone holds focus, and arrows still cannot leave it.
        waitForGone(app.buttons["Close player"], timeout: 9, "the controls never faded")
        for button in [XCUIRemote.Button.up, .down, .left, .right] {
            wait(4.5)  // let the chrome fade again so the next press happens with the controls hidden
            for _ in 0..<2 {
                TVUI.press(button)
                XCTAssertEqual(tabBarFocusCount(app), 0, "\(button) moved focus to the tab bar while controls were hidden")
                XCTAssertTrue(playerHoldsFocus(app), "\(button) moved focus outside the player while controls were hidden")
            }
        }
        XCTAssertTrue(element(app, "tv-player").exists)
        TVUI.attach(self, "testArrowsCannotReachTabsUnderThePlayer-contained")
    }

    func testPlayPauseButtonOnTheRemoteToggles() throws {
        let app = launchPlayer()
        let pause = app.buttons["Pause"]
        XCTAssertTrue(pause.waitForExistence(timeout: 5))
        XCTAssertEqual(pause.value as? String, "Playing")
        XCUIRemote.shared.press(.playPause)
        let play = app.buttons["Play"]
        XCTAssertTrue(play.waitForExistence(timeout: 3), "the remote Play/Pause button did not toggle")
        XCTAssertEqual(play.value as? String, "Paused")
        TVUI.attach(self, "testPlayPauseButtonOnTheRemoteToggles-paused")
    }

    func testSelectRevealsFadedControls() throws {
        let app = launchPlayer()
        waitForGone(app.buttons["Close player"], timeout: 8, "the controls never faded")
        XCTAssertTrue(element(app, "tv-player").exists, "the player marker must survive the fade")
        TVUI.press(.select)
        XCTAssertTrue(app.buttons["Close player"].waitForExistence(timeout: 3), "Select did not reveal the controls")
        TVUI.attach(self, "testSelectRevealsFadedControls-revealed")
    }

    func testArrowRevealsFadedControls() throws {
        let app = launchPlayer()
        waitForGone(app.buttons["Close player"], timeout: 8, "the controls never faded")
        TVUI.press(.down)
        XCTAssertTrue(app.buttons["Close player"].waitForExistence(timeout: 3), "an arrow did not reveal the controls")
    }

    func testControlFocusMovementResetsTheFade() throws {
        let app = launchPlayer()
        XCTAssertTrue(app.buttons["Close player"].waitForExistence(timeout: 5))
        let before = TVUI.snapshot(in: app)
        wait(3)
        TVUI.press(.right)
        let after = TVUI.snapshot(in: app)
        XCTAssertNotEqual(before, after, "right did not move focus between controls")
        wait(2.5)  // 5.5 s after the reveal, 2.5 s after the move: only a reset keeps the controls
        XCTAssertTrue(app.buttons["Close player"].exists, "moving focus between controls did not reset the fade")
    }

    /// Chooser over the player (7B D13/Q6, review A2): focus stays in the sheet through the fade, Cancel is reachable, and
    /// Menu returns to the SAME playing player with fresh controls and focus on Add.
    func testMenuOnTheChooserReturnsToThePlayer() throws {
        let app = TVUI.launch(["-SpotterMultiviewDemo", "four", "-SpotterOpenGame", TVUI.liveGameID])
        XCTAssertTrue(TVUI.focused(in: app).label.hasPrefix("Watch, "))
        TVUI.press(.select)
        XCTAssertTrue(element(app, "tv-player").waitForExistence(timeout: 5))
        XCTAssertNotNil(TVUI.focus(in: app, groups: [(.up, 2), (.right, 3), (.left, 3)]) { $0.label == "Add to Multiview" }, "Add never took focus")
        TVUI.press(.select)
        XCTAssertTrue(app.staticTexts["Multiview Is Full"].waitForExistence(timeout: 5) || element(app, "Multiview Is Full").waitForExistence(timeout: 2), "no chooser")
        XCTAssertEqual(TVUI.focusedRow(app, prefix: "replace-choice.")?.identifier, "replace-choice.0", "chooser did not start on the first Replace row")
        var sawCancel = false
        for button in [XCUIRemote.Button.down, .down, .down, .down, .right, .left, .up] {
            TVUI.press(button)
            let label = TVUI.focused(in: app).label
            XCTAssertTrue(label.hasPrefix("Demo Sports") || label == "Cancel", "focus escaped to '\(label)'")
            if label == "Cancel" { sawCancel = true }
        }
        XCTAssertTrue(sawCancel, "Cancel never took focus")
        wait(5)  // beyond the 4 s fade: the sheet must still hold
        let held = TVUI.focused(in: app).label
        XCTAssertTrue(held.hasPrefix("Demo Sports") || held == "Cancel", "focus left the sheet after the fade: '\(held)'")
        TVUI.attach(self, "testChooserOverPlayer-held")
        TVUI.press(.menu)
        waitForGone(element(app, "Multiview Is Full"), timeout: 3, "Menu did not cancel the chooser")
        XCTAssertTrue(element(app, "tv-player").waitForExistence(timeout: 3), "the player is gone")
        let pause = app.buttons["Pause"]
        XCTAssertTrue(pause.waitForExistence(timeout: 5), "controls did not return with the playing control")
        XCTAssertEqual(pause.value as? String, "Playing")
        let deadline = Date().addingTimeInterval(5)
        while TVUI.focusedLabelOrEmpty(in: app) != "Add to Multiview" && Date() < deadline { wait(0.3) }
        XCTAssertEqual(TVUI.focusedLabelOrEmpty(in: app), "Add to Multiview", "focus did not return to Add")
        TVUI.attach(self, "testChooserOverPlayer-restored")
    }
}
