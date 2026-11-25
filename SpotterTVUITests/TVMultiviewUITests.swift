import XCTest

/// Remote-driven Multiview tests. The starting focus is reached explicitly (never assumed), every wait and move is bounded,
/// and tile state is read as value snapshots (identifier / label / value), never from a lazily re-resolved element.
@MainActor final class TVMultiviewUITests: XCTestCase {
    override func setUp() async throws { continueAfterFailure = false }

    private func element(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any)[identifier]
    }

    private func tiles(_ app: XCUIApplication) -> XCUIElementQuery {
        app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'multiview-tile.'"))
    }

    private func highlights(_ app: XCUIApplication) -> XCUIElementQuery {
        app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'multiview-highlight.'"))
    }

    private struct TileState: Equatable {
        let label: String
        let value: String
    }

    private func states(_ app: XCUIApplication, count: Int = 4) -> [TileState] {
        (0..<count).map {
            let tile = TVUI.tile(app, $0)
            return TileState(label: tile.label, value: (tile.value as? String) ?? "")
        }
    }

    /// Launches the four-tile demo and reaches tile 0 by bounded Down presses from the tab bar (D1).
    private func openFour(_ extra: [String] = []) -> XCUIApplication {
        let app = TVUI.launch(["-SpotterInitialTab", "multiview", "-SpotterMultiviewDemo", "four"] + extra)
        XCTAssertTrue(TVUI.tile(app, 3).waitForExistence(timeout: 10), "four tiles never appeared")
        XCTAssertEqual(tiles(app).count, 4)
        return app
    }

    private func focusFirstTile(_ app: XCUIApplication) -> XCUIElement {
        guard let tile = TVUI.focusTile(app, index: 0) else {
            XCTFail("tile 0 never took focus; trail \(TVUI.lastTrail)")
            return TVUI.tile(app, 0)
        }
        return tile
    }

    private func waitUntil(_ timeout: TimeInterval = 3, _ condition: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() && Date() < deadline { RunLoop.current.run(until: Date().addingTimeInterval(0.2)) }
        return condition()
    }

    private func gone(_ element: XCUIElement, timeout: TimeInterval = 3) -> Bool {
        waitUntil(timeout) { !element.exists }
    }

    // MARK: Focus highlights, Select moves audio (review 3, A1)

    func testArrowingHighlightsAndSelectMovesAudio() throws {
        let app = openFour()
        _ = focusFirstTile(app)
        XCTAssertTrue(TVUI.tile(app, 0).hasFocus)
        XCTAssertEqual(TVUI.tile(app, 0).value as? String, "Audio selected")
        XCTAssertTrue(element(app, "multiview-highlight.0").waitForExistence(timeout: 3), "tile 0 has focus but no rendered highlight")
        TVUI.attach(self, "testArrowing-0-focused-A")

        let before = states(app)
        TVUI.press(.right)
        XCTAssertTrue(waitUntil { TVUI.tile(app, 1).hasFocus }, "right did not move focus to tile 1")
        let strip = element(app, "multiview-highlight.1")
        XCTAssertTrue(strip.waitForExistence(timeout: 3), "tile 1 has focus but no rendered highlight (border/strip)")
        // The strip carries the channel AND the tile's score text (the expected teams/score), taken from the tile's own label.
        let tileParts = before[1].label.components(separatedBy: ", ")
        XCTAssertGreaterThanOrEqual(tileParts.count, 2, "unexpected tile label '\(before[1].label)'")
        XCTAssertTrue(strip.label.hasPrefix("\(tileParts[0]), "), "strip lacks the channel: \(strip.label) vs \(before[1].label)")
        XCTAssertTrue(strip.label.contains(tileParts[1]), "strip lacks the teams/score '\(tileParts[1])': \(strip.label)")
        XCTAssertTrue(gone(element(app, "multiview-highlight.0")), "tile 0 still shows a highlight after focus left it")
        XCTAssertEqual(TVUI.tile(app, 0).value as? String, "Audio selected", "focus alone moved the audio")
        XCTAssertEqual(TVUI.tile(app, 1).value as? String, "Muted")
        TVUI.attach(self, "testArrowing-1-focused-B-audio-still-A")

        TVUI.press(.select)
        XCTAssertTrue(waitUntil { (TVUI.tile(app, 1).value as? String) == "Audio selected" }, "Select did not move audio to tile 1")
        XCTAssertEqual(TVUI.tile(app, 0).value as? String, "Muted")
        XCTAssertTrue(TVUI.tile(app, 1).hasFocus, "Select moved focus")
        XCTAssertTrue(element(app, "multiview-highlight.1").exists)
        XCTAssertEqual(states(app).map(\.label), before.map(\.label), "labels changed: a reload or swap happened")
        TVUI.attach(self, "testArrowing-2-clicked-B-audio-B")
    }

    // MARK: Reach

    func testArrowingReachesEveryTileAndStaysOnTilesAtTheEdge() throws {
        let app = openFour()
        _ = focusFirstTile(app)
        func focusedTile() -> String { TVUI.focused(in: app).identifier }
        // Grid: 0 top-left, 1 top-right, 2 bottom-left, 3 bottom-right.
        TVUI.press(.right)
        XCTAssertEqual(focusedTile(), "multiview-tile.1")
        TVUI.press(.down)
        XCTAssertEqual(focusedTile(), "multiview-tile.3")
        TVUI.press(.left)
        XCTAssertEqual(focusedTile(), "multiview-tile.2")
        TVUI.press(.left)
        XCTAssertTrue(focusedTile().hasPrefix("multiview-tile."), "Left from the leftmost tile left the tiles: \(focusedTile())")
        TVUI.press(.down)
        XCTAssertTrue(focusedTile().hasPrefix("multiview-tile."), "Down from the bottom row left the tiles: \(focusedTile())")
        // Right from each rightmost tile.
        TVUI.press(.right)
        XCTAssertEqual(focusedTile(), "multiview-tile.3")
        TVUI.press(.right)
        XCTAssertTrue(focusedTile().hasPrefix("multiview-tile."), "Right from tile 3 left the tiles: \(focusedTile())")
        TVUI.press(.up)
        XCTAssertEqual(focusedTile(), "multiview-tile.1")
        TVUI.press(.right)
        XCTAssertTrue(focusedTile().hasPrefix("multiview-tile."), "Right from tile 1 left the tiles: \(focusedTile())")
        TVUI.attach(self, "testArrowingReaches-grid")

        // Focus layout: reach "Focus" in the control bar and click it, then visit every tile within a bounded budget.
        XCTAssertNotNil(
            TVUI.focus(in: app, groups: [(.up, 1), (.right, 3), (.left, 3)]) { $0.label == "Focus" }, "Focus never took focus")
        TVUI.press(.select)
        XCTAssertTrue(app.buttons["Focus"].isSelected, "Focus did not become the layout")
        var visited = Set<String>()
        var presses = 0
        var trail: [String] = []
        // Wide Focus layout: the large (audible) tile on the left, the other three stacked in a trailing column (Right from the large tile lands on the middle one).
        let order: [XCUIRemote.Button] = [.right, .down, .up, .up, .down, .left, .right, .down, .left, .up, .right, .left]
        if let first = TVUI.focus(in: app, groups: [(.down, 3)], where: { $0.identifier.hasPrefix("multiview-tile.") }) {
            visited.insert(first.identifier)
            trail.append(first.identifier)
        }
        for button in order where visited.count < 4 && presses < 12 {
            TVUI.press(button)
            presses += 1
            let id = TVUI.focused(in: app).identifier
            trail.append("\(button)>\(id)")
            if id.hasPrefix("multiview-tile.") { visited.insert(id) }
        }
        TVUI.attach(self, "testArrowingReaches-focus-layout")
        XCTAssertEqual(visited, ["multiview-tile.0", "multiview-tile.1", "multiview-tile.2", "multiview-tile.3"],
                       "Focus layout: tiles never reached within \(presses) presses; trail \(trail)")
    }

    // MARK: Stop All

    func testStopAllAsksThenClears() throws {
        let app = openFour()
        _ = focusFirstTile(app)
        XCTAssertTrue(element(app, "multiview-highlight.0").waitForExistence(timeout: 3))
        XCTAssertNotNil(TVUI.focus(in: app, groups: [(.up, 3), (.left, 2)]) { $0.label == "Stop All" }, "Stop All never took focus")
        XCTAssertEqual(highlights(app).count, 0, "highlight survived focus leaving the tiles")
        TVUI.press(.select)
        XCTAssertTrue(element(app, "Stop all streams?").waitForExistence(timeout: 5), "no confirmation")
        // The dialog's own Stop All must take focus (the bar button is behind it).
        let dialogStop = TVUI.focus(in: app, groups: [(.right, 2), (.left, 2)]) {
            $0.label == "Stop All" && self.element(app, "Stop all streams?").exists
        }
        if dialogStop == nil { TVUI.attachTree(self, app, "testStopAll-dialog-tree") }
        XCTAssertNotNil(dialogStop, "the dialog's Stop All never took focus; focused: '\(TVUI.focusedLabelOrEmpty(in: app))'")
        TVUI.attach(self, "testStopAll-confirm")
        TVUI.press(.select)
        XCTAssertTrue(element(app, "No streams in Multiview").waitForExistence(timeout: 3))
        XCTAssertEqual(tiles(app).count, 0)
        TVUI.attach(self, "testStopAll-cleared")
    }

    // MARK: Layout

    func testLayoutChangesOnClickOnly() throws {
        let app = openFour()
        _ = focusFirstTile(app)
        let f0 = TVUI.tile(app, 0).frame, f1 = TVUI.tile(app, 1).frame
        XCTAssertNotNil(TVUI.focus(in: app, groups: [(.up, 1), (.right, 3), (.left, 3)]) { $0.label == "Focus" }, "Focus never took focus")
        XCTAssertEqual(TVUI.tile(app, 0).frame, f0, "focus alone changed the layout")
        XCTAssertEqual(TVUI.tile(app, 1).frame, f1)
        XCTAssertTrue(app.buttons["Grid"].isSelected, "Grid lost its selected trait on focus")
        TVUI.press(.select)
        XCTAssertTrue(waitUntil {
            let big = TVUI.tile(app, 0).frame
            return (1...3).allSatisfy { big.width * big.height > TVUI.tile(app, $0).frame.width * TVUI.tile(app, $0).frame.height }
        }, "the audible tile did not become the large one")
        XCTAssertTrue(app.buttons["Focus"].isSelected)
        TVUI.attach(self, "testLayout-focus-layout")
    }

    // MARK: Tile menu (D4)

    func testTileMenuOffersSwapAndRemove() throws {
        let app = openFour()
        _ = focusFirstTile(app)
        XCUIRemote.shared.press(.select, forDuration: 1.5)
        XCTAssertTrue(TVUI.menuItem(app, "Swap Stream", symbol: TVUI.TileMenuSymbol.swap).waitForExistence(timeout: 5), "no Swap Stream item")
        XCTAssertTrue(TVUI.menuItem(app, "Remove", symbol: TVUI.TileMenuSymbol.remove).exists, "no Remove item")
        XCTAssertFalse(TVUI.menuItem(app, "Retry", symbol: TVUI.TileMenuSymbol.retry).exists, "Retry offered for a healthy tile")
        XCTAssertFalse(TVUI.menuItem(app, "Play audio", symbol: "speaker.wave.2").exists, "Play audio must not be offered (D5)")
        TVUI.attach(self, "testTileMenu-open")
        TVUI.press(.menu)
        XCTAssertTrue(gone(TVUI.menuItem(app, "Swap Stream", symbol: TVUI.TileMenuSymbol.swap)), "Menu did not close the tile menu")
        XCTAssertEqual(TVUI.focused(in: app).identifier, "multiview-tile.0", "focus did not return to the tile")
    }

    func testRemovingTheFocusedTileKeepsFocusOnATile() throws {
        let app = openFour()
        _ = focusFirstTile(app)
        TVUI.press(.right)
        XCTAssertTrue(waitUntil { TVUI.tile(app, 1).hasFocus })
        XCUIRemote.shared.press(.select, forDuration: 1.5)
        XCTAssertTrue(TVUI.menuItem(app, "Remove", symbol: TVUI.TileMenuSymbol.remove).waitForExistence(timeout: 5), "no Remove item")
        XCTAssertNotNil(TVUI.focusMenuItem(app, "Remove", symbol: TVUI.TileMenuSymbol.remove), "Remove never took focus")
        TVUI.attach(self, "testRemoving-menu-focus")
        TVUI.press(.select)
        XCTAssertTrue(waitUntil { self.tiles(app).count == 3 }, "tile count is \(tiles(app).count), not 3")
        let focused = TVUI.focused(in: app)
        XCTAssertTrue(focused.identifier.hasPrefix("multiview-tile."), "focus fell to '\(focused.identifier)' / '\(focused.label)'")
        XCTAssertTrue(waitUntil { self.highlights(app).count == 1 }, "no highlight on the focused tile after removal")
        let audible = (0..<3).filter { (TVUI.tile(app, $0).value as? String) == "Audio selected" }
        XCTAssertEqual(audible.count, 1, "exactly one tile must be audible, got \(audible)")
        TVUI.attach(self, "testRemoving-after")
    }

    // MARK: Empty state

    func testEmptyStateOffersBrowseGames() throws {
        let app = TVUI.launch(["-SpotterInitialTab", "multiview"])
        XCTAssertTrue(element(app, "No streams in Multiview").waitForExistence(timeout: 10))
        XCTAssertNotNil(TVUI.focus(in: app, groups: [(.down, 3)]) { $0.label == "Browse Games" }, "Browse Games never took focus")
        TVUI.attach(self, "testEmptyState-focused")
        TVUI.press(.select)
        // Tab buttons never report isSelected on tvOS 27.2: the Games content is the oracle.
        let games = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'card.' OR identifier BEGINSWITH 'hero.'"))
        XCTAssertTrue(waitUntil(5) { games.count > 0 }, "Browse Games did not open the Games tab")
    }

    // MARK: Chooser and swap picker (Task 10)

    private func channelName(_ label: String) -> String { label.components(separatedBy: ", ").first ?? label }

    private func tileChannels(_ app: XCUIApplication, count: Int = 4) -> [String] {
        (0..<count).map { channelName(TVUI.tile(app, $0).label) }
    }

    /// Opens the swap picker for the already-focused tile through its long-press menu.
    private func openSwapFromMenu(_ app: XCUIApplication) -> Bool {
        XCUIRemote.shared.press(.select, forDuration: 1.5)
        guard TVUI.menuItem(app, "Swap Stream", symbol: TVUI.TileMenuSymbol.swap).waitForExistence(timeout: 5) else { return false }
        guard TVUI.focusMenuItem(app, "Swap Stream", symbol: TVUI.TileMenuSymbol.swap) != nil else { return false }
        TVUI.press(.select)
        return element(app, "swap-cancel").waitForExistence(timeout: 5)
    }

    func testReplacementChooserHoldsFocusUntilMenu() throws {
        let app = TVUI.launch(["-SpotterInitialTab", "multiview", "-SpotterMultiviewDemo", "replacement"])
        XCTAssertTrue(app.staticTexts["Incoming: Demo Sports 5"].waitForExistence(timeout: 10), "no chooser")
        // First focus, before any arrow, is the first Replace row.
        let first = TVUI.focused(in: app)
        XCTAssertEqual(TVUI.focusedRow(app, prefix: "replace-choice.")?.identifier, "replace-choice.0", "chooser did not start on the first Replace row: '\(first.label)'")
        var sawCancel = false
        var trail: [String] = []
        for button in [XCUIRemote.Button.down, .down, .down, .down, .right, .right, .left, .up, .up] {
            TVUI.press(button)
            let f = TVUI.focused(in: app)
            trail.append("\(f.identifier)|\(f.label)")
            XCTAssertTrue(f.label.hasPrefix("Demo Sports") || f.label == "Cancel", "focus escaped the sheet: \(trail)")
            XCTAssertFalse(f.identifier.hasPrefix("multiview-tile."), "a tile took focus: \(trail)")
            XCTAssertFalse((f.value as? String) == "Audio selected" || (f.value as? String) == "Muted", "tile state on focus: \(trail)")
            if f.label == "Cancel" { sawCancel = true }
        }
        XCTAssertTrue(sawCancel, "Cancel never took focus; trail \(trail)")
        TVUI.attach(self, "testChooser-focus-held")
        TVUI.press(.menu)
        XCTAssertTrue(gone(app.staticTexts["Incoming: Demo Sports 5"]), "Menu did not dismiss the chooser")
        XCTAssertTrue(TVUI.tile(app, 3).waitForExistence(timeout: 3))
        XCTAssertEqual(tiles(app).count, 4)
        XCTAssertEqual(tileChannels(app), ["Demo Sports 1", "Demo Sports 2", "Demo Sports 3", "Demo Sports 4"])
    }

    func testChooserCancelButtonCancels() throws {
        let app = TVUI.launch(["-SpotterInitialTab", "multiview", "-SpotterMultiviewDemo", "replacement"])
        XCTAssertTrue(app.staticTexts["Incoming: Demo Sports 5"].waitForExistence(timeout: 10))
        XCTAssertNotNil(TVUI.focus(in: app, groups: [(.down, 6)]) { $0.label == "Cancel" }, "Cancel never took focus")
        TVUI.press(.select)
        XCTAssertTrue(gone(app.staticTexts["Incoming: Demo Sports 5"]), "Cancel did not dismiss the chooser")
        XCTAssertTrue(TVUI.tile(app, 3).waitForExistence(timeout: 3))
        XCTAssertEqual(tiles(app).count, 4)
        XCTAssertEqual(tileChannels(app), ["Demo Sports 1", "Demo Sports 2", "Demo Sports 3", "Demo Sports 4"])
    }

    func testSwapPickerOpensAndMenuCancels() throws {
        let app = TVUI.launch(["-SpotterInitialTab", "multiview", "-SpotterMultiviewDemo", "swap"])
        XCTAssertTrue(element(app, "swap-cancel").waitForExistence(timeout: 10), "the swap picker did not open")
        XCTAssertTrue(app.staticTexts["Swap Stream"].exists || element(app, "Swap Stream").exists, "no Swap Stream title")
        TVUI.attach(self, "testSwapPicker-open")
        TVUI.press(.menu)
        XCTAssertTrue(gone(element(app, "swap-cancel")), "Menu did not dismiss the picker")
        XCTAssertTrue(TVUI.tile(app, 1).waitForExistence(timeout: 3))
        XCTAssertEqual(tiles(app).count, 2)
        XCTAssertEqual(tileChannels(app, count: 2), ["Demo Sports 1", "Demo Sports 2"])
    }

    func testSwapPickerChoiceReplacesOnlyThatTile() throws {
        let app = TVUI.launch(["-SpotterInitialTab", "multiview", "-SpotterMultiviewDemo", "swap"])
        XCTAssertTrue(element(app, "swap-cancel").waitForExistence(timeout: 10))
        let before = ["Demo Sports 1", "Demo Sports 2"]  // the fixture, known before the picker covered the tiles
        var chosen: String?
        var trail: [String] = []
        for _ in 0..<14 {
            if let row = TVUI.focusedRow(app, prefix: "swap-choice."), !before.contains(channelName(row.label)), !row.label.contains("already in Multiview") {
                chosen = channelName(row.label); break
            }
            trail.append(TVUI.focusedRow(app, prefix: "swap-choice.")?.label ?? TVUI.focusedLabelOrEmpty(in: app))
            TVUI.press(.down)
        }
        let name = try XCTUnwrap(chosen, "no enabled choice differing from both assignments; trail \(trail)")
        TVUI.attach(self, "testSwapChoice-focused-\(name)")
        TVUI.press(.select)
        XCTAssertTrue(gone(element(app, "swap-cancel")), "picker did not dismiss after choosing")
        XCTAssertTrue(waitUntil(5) { self.channelName(TVUI.tile(app, 0).label) == name }, "tile 0 did not take '\(name)'")
        XCTAssertEqual(channelName(TVUI.tile(app, 1).label), "Demo Sports 2", "the other tile changed")
        XCTAssertEqual(tiles(app).count, 2)
        TVUI.attach(self, "testSwapChoice-replaced")
    }

    func testTileMenuSwapOpensThePicker() throws {
        let app = openFour()
        guard TVUI.focusTile(app, index: 2) != nil else { return XCTFail("tile 2 never took focus; \(TVUI.lastTrail)") }
        XCTAssertTrue(openSwapFromMenu(app), "Swap Stream did not open the picker")
        XCTAssertTrue(element(app, "swap-cancel").exists)
        TVUI.attach(self, "testTileMenuSwap-picker")
        TVUI.press(.menu)
        XCTAssertTrue(gone(element(app, "swap-cancel")), "Menu did not dismiss the picker")
        XCTAssertEqual(TVUI.focused(in: app).identifier, "multiview-tile.2", "focus did not return to the swapped tile")
        // V13: Menu reached the scoped setter, so the SAME tile can open it again.
        XCTAssertTrue(openSwapFromMenu(app), "the picker did not reopen on the same tile")
        TVUI.press(.menu)
        XCTAssertTrue(gone(element(app, "swap-cancel")))
    }
}
