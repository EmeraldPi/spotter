import XCTest

/// Phase 7D Tasks 13–14: Settings, Favorites/League/Hidden editing with Move/Remove/Unhide buttons, the hour steppers, the
/// appearance picker, About, licenses and Diagnostics. Demo mode (no network). Every wait is bounded.
@MainActor final class TVSettingsUITests: XCTestCase {
    override func setUp() async throws { continueAfterFailure = false }

    private func rows(_ app: XCUIApplication, _ prefix: String) -> XCUIElementQuery {
        TVUI.elements(app, identifierPrefix: prefix)
    }

    private func name(of label: String) -> String { label.components(separatedBy: ", ").first ?? label }

    private func waitFor(_ app: XCUIApplication, _ timeout: TimeInterval = 3, _ condition: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() && Date() < deadline { RunLoop.current.run(until: Date().addingTimeInterval(0.25)) }
        return condition()
    }

    func testFavoritesMoveDownReordersAndRemoveDrops() throws {
        let app = TVUI.launch(["-SpotterPhase5Demo", "favorites", "-SpotterInitialTab", "settings"])
        XCTAssertTrue(TVUI.element(app, "favorite-row.1").waitForExistence(timeout: 10), "favorites missing")
        let before = rows(app, "favorite-row.").count
        XCTAssertGreaterThanOrEqual(before, 3)
        let first = name(of: TVUI.element(app, "favorite-row.0").label)
        let second = name(of: TVUI.element(app, "favorite-row.1").label)
        XCTAssertNotEqual(first, second)
        TVUI.assertEveryControlIsLabeled(app, minimum: 4)

        let moveDown = "Move \(first) down"
        XCTAssertNotNil(TVUI.focusLabel(app, moveDown, groups: [(.down, 4), (.right, 3), (.left, 3), (.up, 4)]), "\(moveDown) never took focus")
        TVUI.attach(self, "favorites-move-down-focused")
        TVUI.press(.select)
        XCTAssertTrue(waitFor(app) {
            self.name(of: TVUI.element(app, "favorite-row.0").label) == second
                && self.name(of: TVUI.element(app, "favorite-row.1").label) == first
        }, "the rows did not swap: row0 '\(TVUI.element(app, "favorite-row.0").label)'")

        let remove = "Remove \(second)"
        // Up once only (a second Up would leave the list for the tab bar and Left there would switch tabs).
        let removeFocus = TVUI.focusLabel(app, remove, groups: [(.up, 1), (.right, 3), (.left, 3), (.down, 1)])
        if removeFocus == nil { TVUI.attachTree(self, app, "favorites-remove-tree"); TVUI.attach(self, "favorites-remove") }
        XCTAssertNotNil(removeFocus, "\(remove) never took focus")
        TVUI.attach(self, "favorites-remove-focused")
        TVUI.press(.select)
        XCTAssertTrue(waitFor(app) { self.rows(app, "favorite-row.").count == before - 1 }, "the row count did not drop")
        XCTAssertFalse(TVUI.element(app, "favorite-row.0").label.hasPrefix(second), "the removed team is still first")
    }

    func testHiddenLeagueUnhideRemovesTheRow() throws {
        let app = TVUI.launch(["-SpotterPhase5Demo", "hidden", "-SpotterInitialTab", "settings"])
        XCTAssertTrue(TVUI.element(app, "hidden-row.1").waitForExistence(timeout: 10), "two hidden leagues expected")
        XCTAssertEqual(rows(app, "hidden-row.").count, 2)
        TVUI.assertEveryControlIsLabeled(app, minimum: 3)
        let first = TVUI.element(app, "hidden-row.0").label
        let unhide = "Unhide \(first)"
        XCTAssertNotNil(TVUI.focusLabel(app, unhide, groups: [(.down, 4), (.right, 3), (.left, 3), (.up, 4)]), "\(unhide) never took focus")
        TVUI.attach(self, "hidden-unhide-focused")
        TVUI.press(.select)
        XCTAssertTrue(waitFor(app) { self.rows(app, "hidden-row.").count == 1 }, "one row should remain")
        XCTAssertNotEqual(TVUI.element(app, "hidden-row.0").label, first)
    }

    /// League Order: a real move through the remote (Move Up on the second row swaps the first two rows).
    func testLeagueOrderMoveUpSwapsTheFirstTwoRows() throws {
        let app = TVUI.launch(["-SpotterPhase5Demo", "order", "-SpotterInitialTab", "settings"])
        XCTAssertTrue(TVUI.element(app, "league-row.1").waitForExistence(timeout: 10), "league rows missing")
        TVUI.assertEveryControlIsLabeled(app, minimum: 3)
        let first = TVUI.element(app, "league-row.0").label
        let second = TVUI.element(app, "league-row.1").label
        let moveUp = "Move \(second) up"
        XCTAssertNotNil(TVUI.focusLabel(app, moveUp, groups: [(.down, 4), (.right, 3), (.left, 3), (.up, 4)]), "\(moveUp) never took focus")
        TVUI.press(.select)
        XCTAssertTrue(waitFor(app) {
            TVUI.element(app, "league-row.0").label == second && TVUI.element(app, "league-row.1").label == first
        }, "the leagues did not swap")
    }

    func testHourStepperChangesOnClickOnly() throws {
        let app = TVUI.launch(["-SpotterPhase5Demo", "settings", "-SpotterInitialTab", "settings"])
        let channel = app.staticTexts["24 hours"]
        if !channel.waitForExistence(timeout: 10) { TVUI.attachTree(self, app, "settings-root-tree"); TVUI.attach(self, "settings-root") }
        XCTAssertTrue(channel.exists, "channel interval missing")
        // Down into the channel row (either of its buttons), then sideways to Increase: never Up/Left from the top (tabs).
        var trail: [String] = []
        let row = TVUI.focus(in: app, groups: [(.down, 12)]) { trail.append($0.label); return $0.label.hasSuffix("channel refresh interval") }
        if row == nil { TVUI.attach(self, "stepper-row-not-focused") }
        XCTAssertNotNil(row, "the channel row never took focus; trail \(trail)")
        XCTAssertNotNil(TVUI.focusLabel(app, "Increase channel refresh interval", groups: [(.right, 2), (.left, 2)]), "the Increase button never took focus")
        TVUI.attach(self, "testHourStepperChangesOnClickOnly-focused")
        XCTAssertTrue(app.staticTexts["24 hours"].exists, "focus alone changed the value")
        XCTAssertFalse(app.staticTexts["25 hours"].exists)
        TVUI.press(.select)
        XCTAssertTrue(app.staticTexts["25 hours"].waitForExistence(timeout: 3), "a click did not step the value")
        XCTAssertFalse(app.staticTexts["24 hours"].exists)
        XCTAssertTrue(app.staticTexts["4 hours"].exists, "the guide interval must be untouched")
        TVUI.assertEveryControlIsLabeled(app, minimum: 6)
    }

    /// V-AP: the shared Picker's segmented chooser selects on FOCUS on tvOS 27.2, so Settings uses click-to-select buttons
    /// (`TVAppearanceSection`): focus alone never selects, a click does, and the selected trait moves.
    func testAppearancePickerSelectsOnClick() throws {
        let app = TVUI.launch(["-SpotterPhase5Demo", "settings", "-SpotterInitialTab", "settings"])
        XCTAssertTrue(app.staticTexts["24 hours"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["System"].isSelected, "System should start selected")
        XCTAssertNotNil(TVUI.focus(in: app, groups: [(.down, 8)]) { ["System", "Dark", "Light"].contains($0.label) }, "the chooser never took focus")
        XCTAssertNotNil(TVUI.focusLabel(app, "Dark", groups: [(.right, 2), (.left, 2)]), "the Dark choice never took focus")
        TVUI.attach(self, "testAppearancePickerSelectsOnClick-focused")
        XCTAssertTrue(app.buttons["System"].isSelected, "focus alone changed the selection")
        XCTAssertFalse(app.buttons["Dark"].isSelected)
        TVUI.press(.select)
        let selected = NSPredicate(format: "isSelected == true")
        expectation(for: selected, evaluatedWith: app.buttons["Dark"])
        waitForExpectations(timeout: 5)
        XCTAssertFalse(app.buttons["System"].isSelected, "System is still selected after the click")
        TVUI.attach(self, "testAppearancePickerSelectsOnClick-selected")
    }

    // MARK: Task 14: About, licenses, Diagnostics

    /// A license is read with the remote alone: Down walks the paragraphs until the LAST one has focus (stronger than
    /// `isHittable`), within a bounded number of presses.
    func testLicenseScrollsToTheEndWithTheRemote() throws {
        let app = TVUI.launch(["-SpotterPhase5Demo", "license", "-SpotterInitialTab", "settings"])
        XCTAssertTrue(TVUI.element(app, "license-paragraph.0").waitForExistence(timeout: 10), "the license did not load")
        let last = TVUI.element(app, "license-last-paragraph")
        var presses = 0
        while presses < 200 && !(last.exists && last.hasFocus) {
            TVUI.press(.down)
            presses += 1
        }
        XCTAssertTrue(last.exists && last.hasFocus, "the last paragraph never took focus in \(presses) presses")
        TVUI.attach(self, "license-end-focused")
    }

    /// About: the engine version is shown, external URLs are text (no link elements), the page sweeps clean, and an INTERNAL
    /// disclosure row still navigates (and sweeps clean) before Menu returns.
    func testAboutListsTheEngineVersion() throws {
        let app = TVUI.launch(["-SpotterPhase5Demo", "about", "-SpotterInitialTab", "settings"])
        let version = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS '7.70.0'")).firstMatch
        XCTAssertTrue(version.waitForExistence(timeout: 10), "the engine version is not shown")
        XCTAssertEqual(app.links.count, 0, "external URLs must be text, not links")
        TVUI.assertEveryControlIsLabeled(app, minimum: 3)
        TVUI.attach(self, "testAboutListsTheEngineVersion-about")

        XCTAssertNotNil(TVUI.focus(in: app, groups: [(.down, 30)]) { $0.label.hasPrefix("AetherEngine, LGPL") }, "the AetherEngine disclosure row never took focus")
        TVUI.press(.select)
        let license = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'LGPL-3.0'")).firstMatch
        XCTAssertTrue(license.waitForExistence(timeout: 5), "the disclosure did not open")
        XCTAssertEqual(app.links.count, 0)
        TVUI.assertEveryControlIsLabeled(app, minimum: 2)
        TVUI.attach(self, "testAboutListsTheEngineVersion-disclosure")
        TVUI.press(.menu)
        XCTAssertTrue(version.waitForExistence(timeout: 5), "Menu did not return to About")
    }

    func testDiagnosticsToggleFlipsOnClick() throws {
        let app = TVUI.launch(["-SpotterPhase5Demo", "settings", "-SpotterInitialTab", "settings"])
        XCTAssertTrue(app.staticTexts["24 hours"].waitForExistence(timeout: 10))
        XCTAssertNotNil(TVUI.focus(in: app, groups: [(.down, 14)]) { $0.label == "Diagnostics" }, "the Diagnostics row never took focus")
        TVUI.press(.select)
        let toggle = TVUI.element(app, "diagnostics-verbose-toggle")
        XCTAssertTrue(toggle.waitForExistence(timeout: 5), "Diagnostics did not open")
        XCTAssertEqual(toggle.value as? String, "Off")
        XCTAssertNotNil(TVUI.focus(in: app, groups: [(.down, 14)]) { $0.identifier == "diagnostics-verbose-toggle" || $0.label.hasPrefix("Verbose") }, "the toggle never took focus")
        TVUI.press(.select)
        let on = NSPredicate(format: "value == 'On'")
        expectation(for: on, evaluatedWith: toggle)
        waitForExpectations(timeout: 5)
        TVUI.assertEveryControlIsLabeled(app, minimum: 1)
        TVUI.attach(self, "diagnostics")
    }
}
