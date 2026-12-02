import XCTest

/// The tvOS iCloud section, driven by the remote under `-SpotterDemoContent -SpotterSyncDemo conflict` (a fixed snapshot the
/// section mutates locally; nothing touches iCloud). Every wait is bounded.
@MainActor final class TVSyncSettingsUITests: XCTestCase {
    override func setUp() async throws { continueAfterFailure = false }

    private let toggle = "Sync with iCloud"
    private let useOther = "Use ‘panel.example.com’"
    private let keep = "Keep"

    private func launch() -> XCUIApplication {
        let app = TVUI.launch(["-SpotterSyncDemo", "conflict", "-SpotterInitialTab", "settings"])
        XCTAssertTrue(app.tabBars.buttons["Settings"].waitForExistence(timeout: 10), "the Settings tab never appeared")
        RunLoop.current.run(until: Date().addingTimeInterval(1))
        return app
    }

    private func focusToggle(_ app: XCUIApplication) -> XCUIElement? {
        TVUI.focusLabel(app, toggle, groups: [(.down, 16)])
    }

    private func value(_ app: XCUIApplication) -> String {
        (app.buttons[toggle].value as? String) ?? ""
    }

    private func waitFor(_ timeout: TimeInterval = 3, _ condition: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() && Date() < deadline { RunLoop.current.run(until: Date().addingTimeInterval(0.25)) }
        return condition()
    }

    /// Down from the rows above reaches the toggle; focus alone never flips it; a click flips it and focus stays on it.
    func testToggleFlipsOnClickAndFocusStaysOnIt() throws {
        let app = launch()
        XCTAssertNotNil(focusToggle(app), "the Sync with iCloud button never took focus")
        TVUI.attach(self, "sync-toggle-focused")
        XCTAssertEqual(value(app), "On", "focus alone must not change the value")
        TVUI.press(.select)
        XCTAssertTrue(waitFor { self.value(app) == "Off" }, "a click did not flip On to Off (value '\(self.value(app))')")
        XCTAssertEqual(TVUI.focusedLabelOrEmpty(in: app), toggle, "focus left the toggle after the click")
        TVUI.attach(self, "sync-toggle-off")
        TVUI.press(.select)
        XCTAssertTrue(waitFor { self.value(app) == "On" }, "a second click did not flip back to On")
        XCTAssertEqual(TVUI.focusedLabelOrEmpty(in: app), toggle, "focus left the toggle after the second click")
    }

    /// Moving across the section never changes the value (focus is not selection).
    func testMovingFocusAcrossTheSectionNeverFlipsTheToggle() throws {
        let app = launch()
        XCTAssertNotNil(focusToggle(app))
        TVUI.press(.down)
        TVUI.press(.down)
        TVUI.press(.up)
        TVUI.press(.up)
        XCTAssertEqual(value(app), "On")
        XCTAssertTrue(app.buttons[useOther].exists || app.buttons[keep].exists)
    }

    /// Both conflict choices are reachable: Down from the toggle, then Right.
    func testBothConflictButtonsAreReachable() throws {
        let app = launch()
        XCTAssertNotNil(focusToggle(app))
        XCTAssertNotNil(TVUI.focusLabel(app, useOther, groups: [(.down, 1), (.right, 2), (.left, 2)]), "Use ‘…’ never took focus")
        TVUI.attach(self, "sync-use-focused")
        XCTAssertNotNil(TVUI.focusLabel(app, keep, groups: [(.right, 2)]), "Keep never took focus")
        TVUI.attach(self, "sync-keep-focused")
        TVUI.assertEveryControlIsLabeled(app, minimum: 3)
    }

    /// "Use ‘…’" removes the conflict row; focus lands on a remaining control (never nowhere).
    func testUseRemovesTheRowAndFocusMovesToTheNextControl() throws {
        let app = launch()
        XCTAssertNotNil(focusToggle(app))
        XCTAssertNotNil(TVUI.focusLabel(app, useOther, groups: [(.down, 1), (.right, 2), (.left, 2)]), "Use ‘…’ never took focus")
        TVUI.press(.select)
        XCTAssertTrue(waitFor { !app.buttons[self.useOther].exists && !app.buttons[self.keep].exists }, "the conflict row is still there")
        let landed = TVUI.focusedLabelOrEmpty(in: app)
        TVUI.attach(self, "sync-after-use")
        // Observed on tvOS 27.2: the section's only remaining focus stop below the toggle is the footer, and the
        // system lands there deterministically. Asserted by name (not merely non-empty) so a regression to focus
        // loss or to the wrong control fails.
        XCTAssertTrue(landed.hasPrefix("Up to date"), "focus landed on '\(landed)', expected the footer")
        XCTAssertTrue(app.buttons[toggle].exists, "the toggle must remain")
    }

    /// "Keep" also removes the row.
    func testKeepRemovesTheRow() throws {
        let app = launch()
        XCTAssertNotNil(focusToggle(app))
        XCTAssertNotNil(TVUI.focusLabel(app, useOther, groups: [(.down, 1), (.right, 2), (.left, 2)]))
        XCTAssertNotNil(TVUI.focusLabel(app, keep, groups: [(.right, 2)]))
        TVUI.press(.select)
        XCTAssertTrue(waitFor { !app.buttons[self.keep].exists && !app.buttons[self.useOther].exists }, "the conflict row is still there")
        let landed = TVUI.focusedLabelOrEmpty(in: app)
        XCTAssertTrue(landed.hasPrefix("Up to date"), "focus landed on '\(landed)', expected the footer")
    }

    /// The footer is a focus stop (plain text is not), reached with Down from the conflict buttons.
    func testFooterIsAFocusStop() throws {
        let app = launch()
        XCTAssertNotNil(focusToggle(app))
        var trail: [String] = []
        let found = TVUI.focus(in: app, groups: [(.down, 4)]) {
            trail.append("\($0.identifier)|\($0.label)")
            return $0.identifier == "sync-footer" || $0.label.hasPrefix("Up to date")
        }
        if found == nil { TVUI.attachTree(self, app, "sync-footer-tree") }
        XCTAssertNotNil(found, "the footer never took focus; trail \(trail)")
        TVUI.attach(self, "sync-footer-focused")
    }
}
