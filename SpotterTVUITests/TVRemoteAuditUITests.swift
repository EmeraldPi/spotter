import XCTest

/// Phase 7E Task 15 (D1): only the remote-interaction GAPS 7A-7D did not already assert, each with an oracle that proves the real
/// end / state / landing (plan §0). Traceability to the existing tests lives in the verification record.
@MainActor final class TVRemoteAuditUITests: XCTestCase {
    override func setUp() async throws { continueAfterFailure = false }

    private func waitUntil(_ timeout: TimeInterval = 3, _ condition: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() && Date() < deadline { RunLoop.current.run(until: Date().addingTimeInterval(0.2)) }
        return condition()
    }

    private func tiles(_ app: XCUIApplication) -> XCUIElementQuery { TVUI.elements(app, identifierPrefix: "multiview-tile.") }

    private func channelName(_ label: String) -> String { label.components(separatedBy: ", ").first ?? label }

    private func tileChannels(_ app: XCUIApplication, count: Int) -> [String] {
        (0..<count).map { channelName(TVUI.tile(app, $0).label) }
    }

    // MARK: 1. Carousel ends (pinned fixture order; progress to the last card; no wrap, no row change)

    /// Walks a carousel: first to its first card (Left), then Right card by card to the end, returning the visited identifiers
    /// and asserting every step stays in the same row (same minY) and never wraps. One more Right must keep the last card.
    private func walkRowToItsEnd(_ app: XCUIApplication, prefix: String, expected: [String]) -> [String] {
        var firstGuard = 0
        var snapshot = TVUI.snapshot(in: app)
        let rowY = snapshot.frame.minY
        while firstGuard < 12 {
            TVUI.press(.left)
            let next = TVUI.snapshot(in: app)
            XCTAssertTrue(next.identifier.hasPrefix(prefix), "Left left the row: \(next.identifier)")
            if next.identifier == snapshot.identifier { break }
            snapshot = next
            firstGuard += 1
        }
        var visited = [snapshot.identifier]
        for _ in 0..<(expected.count + 3) {
            TVUI.press(.right)
            let next = TVUI.snapshot(in: app)
            XCTAssertTrue(next.identifier.hasPrefix(prefix), "Right left the row: \(next.identifier) after \(visited)")
            XCTAssertEqual(next.frame.minY, rowY, accuracy: 14, "Right changed rows at \(next.identifier)")
            if next.identifier == visited.last { break }
            XCTAssertFalse(visited.contains(next.identifier), "Right wrapped back to \(next.identifier): \(visited)")
            visited.append(next.identifier)
        }
        return visited
    }

    func testFeaturedRowRightEndStaysOnTheLastCard() throws {
        let app = TVUI.launch(["-SpotterInitialTab", "games"])
        XCTAssertTrue(app.tabBars.buttons["Games"].waitForExistence(timeout: 10))
        XCTAssertNotNil(TVUI.focus(in: app, groups: [(.down, 8)]) { $0.identifier.hasPrefix("hero.") }, "no hero card took focus")
        let expected = TVUI.featuredGameIDs.map { "hero.\($0)" }
        let visited = walkRowToItsEnd(app, prefix: "hero.", expected: expected)
        TVUI.attach(self, "featured-row-end")
        XCTAssertEqual(visited, expected, "the Featured row did not progress through every fixture card in order to the last one")
        TVUI.press(.right)
        XCTAssertEqual(TVUI.snapshot(in: app).identifier, expected.last, "one more Right moved off the last Featured card")
    }

    func testLeagueRowRightEndStaysInTheRow() throws {
        let app = TVUI.launch(["-SpotterInitialTab", "games"])
        XCTAssertTrue(app.tabBars.buttons["Games"].waitForExistence(timeout: 10))
        XCTAssertNotNil(TVUI.focus(in: app, groups: [(.down, 8)]) { $0.identifier.hasPrefix("hero.") }, "no hero card took focus")
        TVUI.press(.down)  // the league header
        TVUI.press(.down)  // a card of the first league row
        XCTAssertTrue(TVUI.snapshot(in: app).identifier.hasPrefix("card."), "Down did not land on a league-row card")
        let expected = TVUI.firstLeagueRowGameIDs.map { "card.\($0)" }
        let visited = walkRowToItsEnd(app, prefix: "card.", expected: expected)
        TVUI.attach(self, "league-row-end")
        XCTAssertEqual(visited, expected, "the first league row did not progress through every fixture card in order to the last one")
        TVUI.press(.right)
        XCTAssertEqual(TVUI.snapshot(in: app).identifier, expected.last, "one more Right moved off the last league-row card")
    }

    // MARK: 2. The selected choice shows a decorative checkmark (D2)

    /// Same-button width and crops before/after a click at the SAME focus state. A decorative glyph is not an AX child (never
    /// required to be one); the width growth is the programmatic oracle, the attached crops are the inspected visual proof.
    private func attachCrop(_ element: XCUIElement, _ name: String) {
        let attachment = XCTAttachment(screenshot: element.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func assertSelectionAddsAGlyph(
        _ app: XCUIApplication, group: String, focusUnselected target: String, previouslySelected: String,
        refocus: [(XCUIRemote.Button, Int)]
    ) {
        let button = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", target)).firstMatch
        let other = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", previouslySelected)).firstMatch
        XCTAssertTrue(button.exists && other.exists, "\(group): buttons missing")
        XCTAssertFalse(button.isSelected, "\(group): \(target) must start unselected")
        XCTAssertTrue(other.isSelected, "\(group): \(previouslySelected) must start selected")
        let label = button.label
        let otherLabel = other.label
        let beforeWidth = button.frame.width, otherBefore = other.frame.width
        XCTAssertNotNil(TVUI.focus(in: app, groups: [(.right, 3), (.left, 3)]) { $0.label == label }, "\(group): \(target) never took focus")
        attachCrop(button, "\(group)-\(target)-unselected-focused")
        attachCrop(other, "\(group)-\(previouslySelected)-selected-unfocused")
        TVUI.press(.select)
        XCTAssertTrue(waitUntil { button.isSelected }, "\(group): the click did not select \(target)")
        // Focus landing after a click (recorded, not asserted: the owner decides whether it should stay on the clicked button).
        RunLoop.current.run(until: Date().addingTimeInterval(1))
        let landing = XCTAttachment(string: "\(group): focus landing after clicking \(target): '\(TVUI.focusedLabelOrEmpty(in: app))'")
        landing.name = "\(group)-focus-landing-after-click"
        landing.lifetime = .keepAlways
        add(landing)
        // The crops are compared at the same focus state: bring focus back onto the clicked button (bounded) before cropping.
        XCTAssertNotNil(
            TVUI.focus(in: app, groups: refocus) { $0.label == label },
            "\(group): \(target) could not be refocused after the click; focus is on '\(TVUI.focusedLabelOrEmpty(in: app))'")
        XCTAssertTrue(waitUntil(2) { button.hasFocus }, "\(group): refocused element is \(TVUI.focused(in: app).debugDescription.prefix(200)) but \(target) reports no focus")
        XCTAssertEqual(button.label, label, "\(group): the button name changed")
        XCTAssertEqual(other.label, otherLabel, "\(group): the other button's name changed")
        XCTAssertFalse(other.isSelected)
        let tree = XCTAttachment(string: button.debugDescription)
        tree.name = "\(group)-\(target)-selected-button-tree"
        tree.lifetime = .keepAlways
        add(tree)
        XCTAssertTrue(button.images["checkmark"].exists == false, "\(group): the glyph must be decorative (hidden from AX), not an AX image")
        attachCrop(button, "\(group)-\(target)-selected-focused")
        attachCrop(other, "\(group)-\(previouslySelected)-unselected-unfocused")
        XCTAssertGreaterThan(button.frame.width, beforeWidth + 15, "\(group): selecting \(target) did not add a leading glyph (width \(beforeWidth) -> \(button.frame.width))")
        XCTAssertLessThan(other.frame.width, otherBefore - 15, "\(group): \(previouslySelected) kept its glyph after losing selection")
    }

    func testSelectedChoiceShowsACheckmark() throws {
        // Game page stream kinds: Broadcast starts selected; click Guide.
        var app = TVUI.launch(["-SpotterOpenGame", TVUI.liveGameID])
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Broadcast · '")).firstMatch.waitForExistence(timeout: 10))
        XCTAssertNotNil(TVUI.focus(in: app, groups: [(.down, 1), (.left, 3)]) { $0.label.hasPrefix("Broadcast · ") }, "no kind button took focus")
        assertSelectionAddsAGlyph(app, group: "kinds", focusUnselected: "Guide · ", previouslySelected: "Broadcast · ", refocus: [(.down, 1), (.left, 3), (.right, 3)])
        TVUI.attach(self, "kinds-after")
        app.terminate()

        // Settings appearance: System starts selected; click Dark.
        app = TVUI.launch(["-SpotterPhase5Demo", "settings", "-SpotterInitialTab", "settings"])
        XCTAssertTrue(app.staticTexts["24 hours"].waitForExistence(timeout: 10))
        XCTAssertNotNil(TVUI.focus(in: app, groups: [(.down, 8)]) { ["System", "Dark", "Light"].contains($0.label) }, "the chooser never took focus")
        assertSelectionAddsAGlyph(app, group: "appearance", focusUnselected: "Dark", previouslySelected: "System", refocus: [(.right, 3), (.left, 3)])
        TVUI.attach(self, "appearance-after")
    }

    // MARK: 3. Swap picker Cancel row; exactly one chooser (root and over the player)

    func testSwapPickerCancelRowCancels() throws {
        let app = TVUI.launch(["-SpotterInitialTab", "multiview", "-SpotterMultiviewDemo", "swap"])
        XCTAssertTrue(TVUI.element(app, "swap-cancel").waitForExistence(timeout: 10), "the swap picker did not open")
        let focused = TVUI.focusElement(app, identifier: "swap-cancel", groups: [(.down, 14), (.up, 4)])
        XCTAssertNotNil(focused, "the Cancel row never took focus")
        XCTAssertEqual(TVUI.focusedRow(app, prefix: "swap-cancel")?.identifier, "swap-cancel", "focus is not on the Cancel ROW")
        TVUI.attach(self, "swap-cancel-focused")
        TVUI.press(.select)
        XCTAssertTrue(waitUntil(3) { !TVUI.element(app, "swap-cancel").exists }, "selecting Cancel did not dismiss the picker")
        XCTAssertTrue(TVUI.tile(app, 1).waitForExistence(timeout: 3))
        XCTAssertEqual(tiles(app).count, 2)
        XCTAssertEqual(tileChannels(app, count: 2), ["Demo Sports 1", "Demo Sports 2"], "Cancel changed the ordered assignments")
        TVUI.attach(self, "swap-cancel-dismissed")
    }

    /// Counts the chooser's unique title text (one element type: static text) and its "Incoming" line.
    private func chooserCounts(_ app: XCUIApplication) -> (title: Int, incoming: Int) {
        (app.staticTexts.matching(NSPredicate(format: "label == 'Multiview Is Full'")).count,
         app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Incoming: '")).count)
    }

    func testChooserIsPresentedExactlyOnce() throws {
        // From the root.
        var app = TVUI.launch(["-SpotterInitialTab", "multiview", "-SpotterMultiviewDemo", "replacement"])
        XCTAssertTrue(app.staticTexts["Multiview Is Full"].waitForExistence(timeout: 10), "no chooser")
        RunLoop.current.run(until: Date().addingTimeInterval(2))
        var counts = chooserCounts(app)
        XCTAssertEqual(counts.title, 1, "root: the chooser title appears \(counts.title) times")
        XCTAssertEqual(counts.incoming, 1, "root: the Incoming line appears \(counts.incoming) times")
        TVUI.attach(self, "chooser-root-once")
        TVUI.press(.menu)
        XCTAssertTrue(waitUntil { self.chooserCounts(app).title == 0 }, "root: Menu did not clear the chooser")
        RunLoop.current.run(until: Date().addingTimeInterval(2))
        XCTAssertEqual(chooserCounts(app).title, 0, "root: a second chooser appeared after Menu")
        XCTAssertTrue(TVUI.tile(app, 3).waitForExistence(timeout: 3), "root: the tiles are not back")
        XCTAssertEqual(tileChannels(app, count: 4), ["Demo Sports 1", "Demo Sports 2", "Demo Sports 3", "Demo Sports 4"])
        app.terminate()

        // Over the player (the TVPlayerUITests.testMenuOnTheChooserReturnsToThePlayer path).
        app = TVUI.launch(["-SpotterMultiviewDemo", "four", "-SpotterOpenGame", TVUI.liveGameID])
        XCTAssertTrue(TVUI.focused(in: app).label.hasPrefix("Watch, "))
        TVUI.press(.select)
        XCTAssertTrue(TVUI.element(app, "tv-player").waitForExistence(timeout: 5))
        XCTAssertNotNil(TVUI.focus(in: app, groups: [(.up, 2), (.right, 3), (.left, 3)]) { $0.label == "Add to Multiview" }, "Add never took focus")
        TVUI.press(.select)
        XCTAssertTrue(app.staticTexts["Multiview Is Full"].waitForExistence(timeout: 5), "player: no chooser")
        RunLoop.current.run(until: Date().addingTimeInterval(2))
        counts = chooserCounts(app)
        XCTAssertEqual(counts.title, 1, "player: the chooser title appears \(counts.title) times")
        XCTAssertEqual(counts.incoming, 1, "player: the Incoming line appears \(counts.incoming) times")
        TVUI.attach(self, "chooser-player-once")
        TVUI.press(.menu)
        XCTAssertTrue(waitUntil { self.chooserCounts(app).title == 0 }, "player: Menu did not clear the chooser")
        RunLoop.current.run(until: Date().addingTimeInterval(2))
        XCTAssertEqual(chooserCounts(app).title, 0, "player: a second chooser appeared after Menu")
        XCTAssertTrue(TVUI.element(app, "tv-player").exists, "player: the underlying player is not showing")
        XCTAssertEqual(tiles(app).count, 0, "player: a Multiview tile layer leaked over the player")
    }

    // MARK: 4. Failed-tile menu (Limited Sports 2 and its backup queue)

    func testFailedTileMenuOffersRetryAndTryNext() throws {
        let app = TVUI.launch(["-SpotterInitialTab", "multiview", "-SpotterMultiviewDemo", "connection-limit"])
        XCTAssertTrue(TVUI.tile(app, 3).waitForExistence(timeout: 10), "four tiles never appeared")
        let limitMessage = "connection limit was reached"
        XCTAssertTrue(waitUntil(10) { TVUI.tile(app, 1).label.contains(limitMessage) }, "tile 1 never showed the failure readout: '\(TVUI.tile(app, 1).label)'")
        XCTAssertTrue(TVUI.tile(app, 1).label.hasPrefix("Limited Sports 2, "), "tile 1 is not the seeded Limited Sports 2: '\(TVUI.tile(app, 1).label)'")
        XCTAssertFalse(TVUI.tile(app, 0).label.contains(limitMessage), "the healthy tile 0 also reads as failed")
        // Failed tile: its menu has exactly Retry, Try next stream, Swap Stream, Remove.
        // Tile 0 first (Down from the tab bar), then Right onto the failed tile 1 (the helper's Down-first order would skip it).
        guard TVUI.focus(in: app, groups: [(.down, 3)], where: { $0.identifier == "multiview-tile.0" }) != nil else {
            return XCTFail("tile 0 never took focus")
        }
        TVUI.press(.right)
        guard TVUI.focused(in: app).identifier == "multiview-tile.1" else {
            TVUI.attachTree(self, app, "failed-tile-tree")
            TVUI.attach(self, "failed-tile-not-focused")
            return XCTFail("Right from tile 0 did not reach the failed tile 1: '\(TVUI.focused(in: app).identifier)'")
        }
        XCUIRemote.shared.press(.select, forDuration: 1.5)
        XCTAssertTrue(TVUI.menuItem(app, "Swap Stream", symbol: TVUI.TileMenuSymbol.swap).waitForExistence(timeout: 5), "no menu on the failed tile")
        XCTAssertTrue(TVUI.menuItem(app, "Retry", symbol: TVUI.TileMenuSymbol.retry).exists, "failed tile: no Retry")
        XCTAssertTrue(TVUI.menuItem(app, "Try next stream", symbol: TVUI.TileMenuSymbol.tryNext).exists, "failed tile: no Try next stream (its backup queue holds a free channel)")
        XCTAssertTrue(TVUI.menuItem(app, "Remove", symbol: TVUI.TileMenuSymbol.remove).exists, "failed tile: no Remove")
        TVUI.attach(self, "failed-tile-menu")
        TVUI.press(.menu)
        XCTAssertTrue(waitUntil { !TVUI.menuItem(app, "Swap Stream", symbol: TVUI.TileMenuSymbol.swap).exists }, "Menu did not close the failed tile's menu")
        XCTAssertEqual(TVUI.focused(in: app).identifier, "multiview-tile.1", "focus did not return to the failed tile")
        // A verified healthy tile: Swap and Remove only.
        TVUI.press(.left)
        XCTAssertEqual(TVUI.focused(in: app).identifier, "multiview-tile.0")
        XCUIRemote.shared.press(.select, forDuration: 1.5)
        XCTAssertTrue(TVUI.menuItem(app, "Swap Stream", symbol: TVUI.TileMenuSymbol.swap).waitForExistence(timeout: 5))
        XCTAssertFalse(TVUI.menuItem(app, "Retry", symbol: TVUI.TileMenuSymbol.retry).exists, "healthy tile offers Retry")
        XCTAssertFalse(TVUI.menuItem(app, "Try next stream", symbol: TVUI.TileMenuSymbol.tryNext).exists, "healthy tile offers Try next stream")
        XCTAssertTrue(TVUI.menuItem(app, "Remove", symbol: TVUI.TileMenuSymbol.remove).exists)
        TVUI.attach(self, "healthy-tile-menu")
        TVUI.press(.menu)
    }

    // MARK: 5. Stop All landing; pin state; Wrong Game

    func testStopAllLandsOnBrowseGames() throws {
        let app = TVUI.launch(["-SpotterInitialTab", "multiview", "-SpotterMultiviewDemo", "four"])
        XCTAssertTrue(TVUI.tile(app, 3).waitForExistence(timeout: 10))
        XCTAssertNotNil(TVUI.focusTile(app, index: 0), "tile 0 never took focus")
        XCTAssertNotNil(TVUI.focus(in: app, groups: [(.up, 3), (.left, 2)]) { $0.label == "Stop All" }, "Stop All never took focus")
        TVUI.press(.select)
        XCTAssertTrue(TVUI.element(app, "Stop all streams?").waitForExistence(timeout: 5), "no confirmation")
        XCTAssertNotNil(
            TVUI.focus(in: app, groups: [(.right, 2), (.left, 2)]) { $0.label == "Stop All" && TVUI.element(app, "Stop all streams?").exists },
            "the dialog's Stop All never took focus")
        TVUI.press(.select)
        XCTAssertTrue(TVUI.element(app, "No streams in Multiview").waitForExistence(timeout: 3), "the empty state did not appear")
        XCTAssertEqual(tiles(app).count, 0)
        XCTAssertTrue(waitUntil(3) { TVUI.focusedLabelOrEmpty(in: app) == "Browse Games" }, "focus after Stop All is '\(TVUI.focusedLabelOrEmpty(in: app))', not Browse Games")
        TVUI.attach(self, "stop-all-landing")
    }

    private func openLiveGame() -> XCUIApplication {
        let app = TVUI.launch(["-SpotterOpenGame", TVUI.liveGameID])
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Watch, '")).firstMatch.waitForExistence(timeout: 10), "game page did not load")
        return app
    }

    private func labels(_ app: XCUIApplication, beginning text: String) -> XCUIElementQuery {
        app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", text))
    }

    /// Focuses the menu's item by its SF Symbol-scoped title (the menu's own cell, never the row behind it).
    private func focusRowMenuItem(_ app: XCUIApplication, titlePrefix: String) -> Bool {
        TVUI.focus(in: app, groups: [(.up, 3), (.down, 6)]) { focused in
            let item = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", titlePrefix)).firstMatch
            return focused.elementType != .button && item.exists && focused.frame.contains(CGPoint(x: item.frame.midX, y: item.frame.midY))
        } != nil
    }

    /// The broadcast-kind rows by channel name (re-found by identity after re-ranking).
    private func broadcastRow(_ app: XCUIApplication, channel: String) -> XCUIElement? {
        let rows = TVUI.elements(app, identifierPrefix: "stream-row.\(TVUI.multiRowKind).")
        for index in 0..<rows.count where rows.element(boundBy: index).label.hasPrefix(channel) { return rows.element(boundBy: index) }
        return nil
    }

    /// Demo mode disables the `MatchingDriver`, so a pin or Wrong Game never RE-RANKS the list here (the row label's `pinned` tag and a
    /// disappearing row are NOT observable; recorded as a gap). What IS observable: the row menu is built from the live overrides, so
    /// selecting "Always Use for <network>" must flip that row's own menu to the inverse action, and the inverse flips it back.
    func testPinFlipsTheRowMenuToItsInverseAndBack() throws {
        let app = openLiveGame()
        let nonBest = TVUI.nonBestChannel
        let row = try XCTUnwrap(broadcastRow(app, channel: nonBest), "no \(nonBest) row")
        let rowID = row.identifier
        func openMenuOnTheRow() {
            XCTAssertNotNil(TVUI.focus(in: app, groups: [(.down, 10), (.up, 10)]) { $0.identifier == rowID }, "\(nonBest) row never took focus")
            XCUIRemote.shared.press(.select, forDuration: 1.5)
        }
        openMenuOnTheRow()
        XCTAssertTrue(labels(app, beginning: "Always Use for ").firstMatch.waitForExistence(timeout: 5), "no 'Always Use for <network>' item on the \(nonBest) row")
        XCTAssertEqual(labels(app, beginning: "Stop Always Using for ").count, 0, "\(nonBest) starts pinned")
        XCTAssertTrue(focusRowMenuItem(app, titlePrefix: "Always Use for "), "the pin item never took focus")
        TVUI.attach(self, "pin-menu")
        TVUI.press(.select)
        XCTAssertTrue(waitUntil(3) { self.labels(app, beginning: "Always Use for ").count == 0 }, "the menu did not close after the pin")
        // Re-find the row by channel identity, reopen its menu: the inverse is offered and the pin action is not.
        XCTAssertNotNil(broadcastRow(app, channel: nonBest), "\(nonBest) disappeared after a pin")
        openMenuOnTheRow()
        XCTAssertTrue(labels(app, beginning: "Stop Always Using for ").firstMatch.waitForExistence(timeout: 5), "the inverse action is not offered after the pin")
        XCTAssertEqual(labels(app, beginning: "Always Use for ").count, 0, "the pin action is still offered after the pin")
        TVUI.attach(self, "pin-inverse-menu")
        XCTAssertTrue(focusRowMenuItem(app, titlePrefix: "Stop Always Using for "), "the inverse item never took focus")
        TVUI.press(.select)
        XCTAssertTrue(waitUntil(3) { self.labels(app, beginning: "Stop Always Using for ").count == 0 }, "the menu did not close after the unpin")
        openMenuOnTheRow()
        XCTAssertTrue(labels(app, beginning: "Always Use for ").firstMatch.waitForExistence(timeout: 5), "the pin action did not come back after the unpin")
        XCTAssertEqual(labels(app, beginning: "Stop Always Using for ").count, 0)
        TVUI.press(.menu)
    }

    /// Wrong Game must be OFFERED while the menu is open, be selectable, close the menu and leave a stream list behind. That the row then
    /// disappears needs the `MatchingDriver` (disabled in demo mode): a named gap, covered at the model level by `MatchStoreTests`.
    func testWrongGameIsOfferedSelectableAndClosesTheMenu() throws {
        let app = openLiveGame()
        let nonBest = TVUI.nonBestChannel
        let row = try XCTUnwrap(broadcastRow(app, channel: nonBest), "no \(nonBest) row")
        let before = TVUI.elements(app, identifierPrefix: "stream-row.\(TVUI.multiRowKind).").count
        XCTAssertGreaterThanOrEqual(before, 2)
        XCTAssertNotNil(TVUI.focus(in: app, groups: [(.down, 10)]) { $0.identifier == row.identifier }, "the row never took focus")
        XCUIRemote.shared.press(.select, forDuration: 1.5)
        XCTAssertTrue(labels(app, beginning: "Wrong Game").firstMatch.waitForExistence(timeout: 5), "'Wrong Game' is not offered while the menu is open")
        XCTAssertTrue(focusRowMenuItem(app, titlePrefix: "Wrong Game"), "Wrong Game never took focus")
        TVUI.attach(self, "wrong-game-menu")
        TVUI.press(.select)
        XCTAssertTrue(waitUntil(3) { self.labels(app, beginning: "Wrong Game").count == 0 }, "the menu did not close after Wrong Game")
        XCTAssertGreaterThanOrEqual(TVUI.elements(app, identifierPrefix: "stream-row.\(TVUI.multiRowKind).").count, 1, "no stream remains listed")
        // Landing: exactly one focused element (a list cell may be label-less, so name it by its scoped row or its type).
        RunLoop.current.run(until: Date().addingTimeInterval(1))
        let landed = TVUI.focused(in: app)
        let landing = TVUI.focusedRow(app, prefix: "stream-row.")?.identifier ?? "\(landed.elementType.rawValue):'\(landed.label)' id='\(landed.identifier)'"
        let note = XCTAttachment(string: "focus landing after Wrong Game: \(landing)")
        note.name = "wrong-game-landing"
        note.lifetime = .keepAlways
        add(note)
        TVUI.attach(self, "wrong-game-after")
    }

    // MARK: 6. A CONFIRMED source deletion (the existing test only cancels) and where focus lands

    func testConfirmedDeleteRemovesTheSourceAndRecordsTheLanding() throws {
        let app = TVUI.launch(["-SpotterInitialTab", "sources"])
        XCTAssertTrue(TVUI.element(app, "source-row.0").waitForExistence(timeout: 10))
        let rows = { TVUI.elements(app, identifierPrefix: "source-row.").count }
        let before = rows()
        XCTAssertGreaterThanOrEqual(before, 2)
        XCTAssertNotNil(TVUI.focus(in: app, groups: [(.down, 6), (.up, 6)]) { _ in TVUI.focusedRow(app, prefix: "source-row.")?.identifier == "source-row.0" })
        let deleted = TVUI.element(app, "source-row.0").label.components(separatedBy: ", ").first ?? ""
        XCUIRemote.shared.press(.select, forDuration: 1.5)
        XCTAssertNotNil(TVUI.focusMenuItem(app, "Delete", symbol: "trash"), "Delete item unreachable")
        TVUI.press(.select)
        let title = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Delete \(deleted)?")).firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 5), "confirmation missing for '\(deleted)'")
        XCTAssertNotNil(TVUI.focus(in: app, groups: [(.right, 2), (.left, 2)]) { $0.label == "Delete" }, "the confirm button 'Delete' never took focus")
        TVUI.attach(self, "delete-confirm-focused")
        TVUI.press(.select)
        XCTAssertTrue(waitUntil(5) { rows() == before - 1 }, "the source count is \(rows()), not \(before - 1)")
        XCTAssertFalse(app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'source-row.' AND label BEGINSWITH %@", deleted)).firstMatch.exists, "'\(deleted)' is still listed")
        RunLoop.current.run(until: Date().addingTimeInterval(1.5))
        let landing = TVUI.focusedRow(app, prefix: "source-row.")?.identifier ?? TVUI.focusedLabelOrEmpty(in: app)
        let note = XCTAttachment(string: "focus landing after a confirmed delete of '\(deleted)': '\(landing)' (rows now \(rows()))")
        note.name = "delete-landing"
        note.lifetime = .keepAlways
        add(note)
        XCTAssertFalse(landing.isEmpty, "nothing holds focus after the deletion")
        TVUI.attach(self, "delete-landing")
    }
}
