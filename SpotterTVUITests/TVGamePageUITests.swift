import XCTest

@MainActor final class TVGamePageUITests: XCTestCase {
    override func setUp() async throws { continueAfterFailure = false }

    private func element(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any)[identifier]
    }

    private func elements(_ app: XCUIApplication, labelBeginning text: String) -> XCUIElementQuery {
        app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", text))
    }

    private func openLiveGame() -> XCUIApplication {
        let app = TVUI.launch(["-SpotterOpenGame", TVUI.liveGameID])
        XCTAssertTrue(elements(app, labelBeginning: "Watch, ").firstMatch.waitForExistence(timeout: 10), "game page did not load")
        return app
    }

    /// Moves down from Watch until the focused element has `identifier`.
    private func focusRow(_ app: XCUIApplication, _ identifier: String) -> XCUIElement? {
        TVUI.focus(in: app, groups: [(.down, 10)]) { $0.identifier == identifier }
    }

    /// Long-presses the focused row and waits for its menu: "Wrong Game" is its destructive item.
    private func openMenu(_ app: XCUIApplication) -> Bool {
        XCUIRemote.shared.press(.select, forDuration: 1.5)
        return elements(app, labelBeginning: "Wrong Game").firstMatch.waitForExistence(timeout: 5)
    }

    /// Focus the menu's "Add to Multiview" item. While a menu is up the adjacent button (a `.button`) cannot hold focus,
    /// so the focused non-button cell holding that text is the menu's own.
    private func focusMenuAdd(_ app: XCUIApplication, trail: inout [String]) -> Bool {
        var seen: [String] = []
        defer { trail = seen }
        // Menu items are label-less cells (type 75) whose static text carries the title.
        return TVUI.focus(in: app, groups: [(.up, 3), (.down, 6)]) {
            seen.append("\($0.elementType.rawValue):\($0.label)")
            // The menu item is an `Other` labelled "Add to Multiview" whose identifier is its SF Symbol name (the adjacent
            // button is a `Button` with the `stream-add.…` identifier), so the focused cell that contains that element
            // is the menu's own Add.
            let item = app.otherElements.matching(identifier: "plus.rectangle.on.rectangle").matching(NSPredicate(format: "label == %@", "Add to Multiview")).firstMatch
            return $0.elementType != .button && item.exists && $0.frame.contains(CGPoint(x: item.frame.midX, y: item.frame.midY))
        } != nil
    }

    /// The real Multiview tile holds the channel of the row that was added: its label begins with the channel name (the
    /// first field of `MultiviewTileReadout.accessibilityLabel`) and it is the only tile.
    private func assertMultiviewHoldsChannel(_ app: XCUIApplication, _ name: String, _ message: String) {
        XCTAssertTrue(app.tabBars.buttons["Multiview"].waitForExistence(timeout: 5))
        let tile = TVUI.tile(app, 0)
        XCTAssertTrue(tile.waitForExistence(timeout: 5), "\(message): no Multiview tile")
        let deadline = Date().addingTimeInterval(5)
        while !tile.label.hasPrefix("\(name), ") && Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.3))
        }
        XCTAssertTrue(tile.label.hasPrefix("\(name), "), "\(message): wrong channel in the Multiview tile: '\(tile.label)'")
        let all = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'multiview-tile.'"))
        XCTAssertEqual(all.count, 1, "\(message): expected exactly one Multiview tile")
    }

    func testWatchHasInitialFocus() throws {
        let app = openLiveGame()
        let watch = TVUI.focused(in: app)
        XCTAssertTrue(watch.label.hasPrefix("Watch, "), "focus started on '\(watch.label)'")
        TVUI.attach(self, "testWatchHasInitialFocus-watch")
    }

    func testKindButtonsChangeOnClickOnly() throws {
        let app = openLiveGame()
        var trail: [String] = [TVUI.focused(in: app).label]
        let broadcast = TVUI.focus(in: app, groups: [(.down, 1), (.left, 3)]) { trail.append($0.label); return $0.label.hasPrefix("Broadcast · ") }
        XCTAssertNotNil(broadcast, "no Broadcast kind button took focus; trail \(trail)")
        TVUI.press(.right)
        XCTAssertTrue(TVUI.focused(in: app).label.hasPrefix("Guide · "), "right did not reach Guide")
        TVUI.attach(self, "testKindButtonsChangeOnClickOnly-focused")
        XCTAssertTrue(element(app, "National").exists, "focus alone changed the list")
        XCTAssertTrue(elements(app, labelBeginning: "Broadcast · ").firstMatch.isSelected, "Broadcast lost its selected trait on focus")
        TVUI.press(.select)
        let gone = NSPredicate(format: "exists == false")
        expectation(for: gone, evaluatedWith: element(app, "National"))
        waitForExpectations(timeout: 3)
        XCTAssertTrue(elements(app, labelBeginning: "Guide · ").firstMatch.isSelected)
        TVUI.attach(self, "testKindButtonsChangeOnClickOnly-clicked")
    }

    func testRowMenuOffersPinAndWrongGame() throws {
        let app = openLiveGame()
        let rowID = "stream-row.\(TVUI.multiRowKind).0"
        XCTAssertNotNil(focusRow(app, rowID), "row 0 never took focus")
        XCTAssertTrue(openMenu(app), "long press did not present the row menu")
        XCTAssertGreaterThan(elements(app, labelBeginning: "Always Use for").count
            + elements(app, labelBeginning: "Stop Always Using for").count, 0, "no pin/unpin item")
        XCTAssertTrue(elements(app, labelBeginning: "Add to Multiview").count >= 1, "no Add item")
        TVUI.attach(self, "testRowMenuOffersPinAndWrongGame-menu")
        TVUI.press(.menu)
        let wrong = elements(app, labelBeginning: "Wrong Game").firstMatch
        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: wrong)
        waitForExpectations(timeout: 3)
        XCTAssertEqual(TVUI.focused(in: app).identifier, rowID, "Menu did not restore focus to the row")
    }

    /// Review A2: the assigned channel after the NON-best row's Add, for both placements, on fresh sessions.
    func testNonBestRowAddUsesTheRowsAddAction() throws {
        // Leg 1: the adjacent button of row 1.
        var app = openLiveGame()
        let addID = "stream-add.\(TVUI.multiRowKind).1"
        XCTAssertNotNil(focusRow(app, "stream-row.\(TVUI.multiRowKind).1"), "row 1 never took focus")
        TVUI.press(.right)
        XCTAssertEqual(TVUI.focused(in: app).identifier, addID, "right from row 1 did not reach its adjacent Add")
        TVUI.press(.select)
        assertMultiviewHoldsChannel(app, TVUI.nonBestChannel, "adjacent Add")
        TVUI.attach(self, "testNonBestRowAddUsesTheRowsAddAction-adjacent")
        app.terminate()

        // Leg 2: the menu's Add of row 1.
        app = openLiveGame()
        XCTAssertNotNil(focusRow(app, "stream-row.\(TVUI.multiRowKind).1"), "row 1 never took focus")
        XCTAssertTrue(openMenu(app), "long press did not present row 1's menu")
        var trail: [String] = []
        let focusedAdd = focusMenuAdd(app, trail: &trail)
        if !focusedAdd {
            TVUI.attach(self, "testNonBestRowAddUsesTheRowsAddAction-menu-nofocus")
        }
        XCTAssertTrue(focusedAdd, "the menu's Add item never took focus; trail \(trail)")
        TVUI.attach(self, "testNonBestRowAddUsesTheRowsAddAction-menu-focus")
        TVUI.press(.select)
        assertMultiviewHoldsChannel(app, TVUI.nonBestChannel, "menu Add")
        TVUI.attach(self, "testNonBestRowAddUsesTheRowsAddAction-menu")
    }

    func testNoStreamsOffersSearchChannels() throws {
        // `-SpotterNoLogos`: the same fixture game and teams without either ESPN logo URL (no logo request from this run).
        let app = TVUI.launch(["-SpotterNoLogos", "-SpotterOpenGame", TVUI.noMatchGameID])
        XCTAssertTrue(app.buttons["Search Channels"].waitForExistence(timeout: 10))
        XCTAssertNotNil(TVUI.focus(in: app, groups: [(.down, 6)]) { $0.label == "Search Channels" }, "button never took focus")
        TVUI.attach(self, "testNoStreamsOffersSearchChannels-focused")
        TVUI.press(.select)
        XCTAssertTrue(app.tabBars.buttons["Search"].waitForExistence(timeout: 5))
        // tvOS 27.2 does not expose `isSelected` on tab-bar buttons (all report false), so selection is proven by the real
        // Search field being on screen while the game page's own button is gone.
        let field = TVUI.searchField(app)
        XCTAssertTrue(field.waitForExistence(timeout: 5), "the Search field is not showing")
        XCTAssertFalse(app.buttons["Search Channels"].exists, "the game page is still showing")
        // The handed-over query is visible in the field (value exposed on tvOS 27.2)...
        XCTAssertEqual(field.value as? String, TVUI.noMatchSearchQuery, "the field does not hold the handed-over query")
        // ...and the matching GAME is listed. The engine matches every token against ONE team's fields, so neither team alone
        // matches "Jazz Clippers"; the game's name carries both (a result-only check would pass with the input deleted).
        let game = app.descendants(matching: .any).matching(
            NSPredicate(format: "label CONTAINS 'Jazz' AND label CONTAINS 'Clippers'")).firstMatch
        XCTAssertTrue(game.waitForExistence(timeout: 5), "the no-match game is not listed for the handed-over query")
        TVUI.attach(self, "testNoStreamsOffersSearchChannels-search")
    }
}
