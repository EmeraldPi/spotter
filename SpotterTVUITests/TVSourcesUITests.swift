import XCTest

/// Phase 7D Task 11: Sources on the TV, in demo mode (no network). Every wait is bounded; focus moves with bounded presses.
@MainActor final class TVSourcesUITests: XCTestCase {
    override func setUp() async throws { continueAfterFailure = false }

    private static let editorArguments = ["-SpotterEmptyLibrary", "-SpotterInitialTab", "sources", "-SpotterOpenSourceEditor", "add"]
    private let typedURL = "http://example.invalid/list.m3u"

    private func rowCount(_ app: XCUIApplication) -> Int {
        TVUI.elements(app, identifierPrefix: "source-row.").count
    }

    /// Opens the editor from the launched Sources tab: focus "Add Source" and select it.
    private func openEditorFromEmptyState(_ app: XCUIApplication) {
        XCTAssertNotNil(TVUI.focusLabel(app, "Add Source", groups: [(.down, 4)]), "Add Source never took focus")
        TVUI.press(.select)
        XCTAssertTrue(TVUI.element(app, "source-editor-cancel").waitForExistence(timeout: 5), "editor did not open")
    }

    private func closeEditor(_ app: XCUIApplication) {
        XCTAssertNotNil(TVUI.focusElement(app, identifier: "source-editor-cancel", groups: [(.down, 14), (.up, 14)]), "Cancel unreachable")
        TVUI.press(.select)
        let gone = NSPredicate(format: "exists == false")
        expectation(for: gone, evaluatedWith: TVUI.element(app, "source-editor-cancel"))
        waitForExpectations(timeout: 5)
    }

    /// The dialog's title text carries a trailing period in its label ("Delete Home Xtream?."), so match the prefix.
    private func deleteTitle(_ app: XCUIApplication) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Delete Home Xtream?")).firstMatch
    }

    func testEmptyLibraryOffersAddSource() throws {
        let app = TVUI.launch(["-SpotterEmptyLibrary", "-SpotterInitialTab", "sources"])
        XCTAssertTrue(app.staticTexts["No sources yet"].waitForExistence(timeout: 10), "empty state missing")
        TVUI.assertEveryControlIsLabeled(app, minimum: 5)
        openEditorFromEmptyState(app)
        // The add editor shows the M3U fields; Add is disabled until a URL exists. Walk to Cancel, then sweep the whole form.
        XCTAssertTrue(app.textFields["Playlist URL"].exists, "M3U field missing")
        XCTAssertFalse(TVUI.element(app, "source-editor-add").isEnabled, "Add must start disabled")
        XCTAssertNotNil(TVUI.focusElement(app, identifier: "source-editor-cancel", groups: [(.down, 14)]))
        TVUI.assertEveryControlIsLabeled(app, minimum: 3)
        TVUI.attach(self, "testEmptyLibraryOffersAddSource-editor")
        closeEditor(app)
        XCTAssertTrue(app.staticTexts["No sources yet"].exists)
    }

    /// V-KB probe (D3 / Q4): does the tvOS keyboard type into the URL field, and does the model bind it? The evidence either
    /// way is kept: a failure here selects Branch B for the slice, never a skip.
    func testTypedPlaylistURLReachesTheField() throws {
        let app = TVUI.launch(Self.editorArguments)
        let field = app.textFields["Playlist URL"]
        XCTAssertTrue(field.waitForExistence(timeout: 10), "M3U field missing")
        let add = TVUI.element(app, "source-editor-add")
        XCTAssertFalse(add.isEnabled, "Add must start disabled")
        XCTAssertNotNil(TVUI.focus(in: app, groups: [(.down, 4), (.up, 2)]) { $0.elementType == .textField }, "field never took focus")
        TVUI.press(.select)
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "keyboard did not present")
        TVUI.attach(self, "testTypedPlaylistURLReachesTheField-keyboard")
        app.typeText(typedURL)
        TVUI.press(.menu)
        TVUI.attach(self, "testTypedPlaylistURLReachesTheField-after-typing")
        XCTAssertEqual(field.value as? String, typedURL, "the field value did not take the typed text")
        let enabled = NSPredicate(format: "isEnabled == true")
        expectation(for: enabled, evaluatedWith: add)
        waitForExpectations(timeout: 5)
        closeEditor(app)
        XCTAssertTrue(app.staticTexts["No sources yet"].exists, "nothing may be submitted")
    }

    func testEditorCancelReturnsFocusToTheSameRow() throws {
        let app = TVUI.launch(["-SpotterInitialTab", "sources"])
        XCTAssertTrue(TVUI.element(app, "source-row.1").waitForExistence(timeout: 10), "demo sources missing")
        TVUI.assertEveryControlIsLabeled(app, minimum: 3)
        let row = TVUI.focus(in: app, groups: [(.down, 6), (.up, 6)]) { _ in TVUI.focusedRow(app, prefix: "source-row.")?.identifier == "source-row.1" }
        XCTAssertNotNil(row, "source-row.1 never took focus")
        TVUI.press(.select)
        XCTAssertTrue(TVUI.element(app, "source-editor-cancel").waitForExistence(timeout: 5), "edit editor did not open")
        XCTAssertNotNil(TVUI.focusElement(app, identifier: "source-editor-cancel", groups: [(.down, 14)]), "Cancel unreachable")
        TVUI.assertEveryControlIsLabeled(app, minimum: 3)
        TVUI.press(.select)
        let gone = NSPredicate(format: "exists == false")
        expectation(for: gone, evaluatedWith: TVUI.element(app, "source-editor-cancel"))
        waitForExpectations(timeout: 5)
        XCTAssertEqual(TVUI.focusedRow(app, prefix: "source-row.")?.identifier, "source-row.1", "focus did not return to the edited row")
        TVUI.attach(self, "testEditorCancelReturnsFocusToTheSameRow-returned")

        // Add editor with Xtream preselected by a click: the Xtream fields exist and are labelled.
        XCTAssertNotNil(TVUI.focusLabel(app, "Add Source", groups: [(.up, 6), (.down, 6)]), "Add Source row unreachable")
        TVUI.press(.select)
        XCTAssertTrue(TVUI.element(app, "source-editor-cancel").waitForExistence(timeout: 5))
        XCTAssertNotNil(TVUI.focusLabel(app, "Xtream Codes", groups: [(.right, 2), (.down, 3), (.up, 3)]), "Xtream Codes never took focus")
        TVUI.press(.select)
        XCTAssertTrue(app.textFields["Server"].waitForExistence(timeout: 5), "Server field missing")
        XCTAssertTrue(app.textFields["Username"].exists, "Username field missing")
        XCTAssertTrue(app.secureTextFields["Password"].exists, "Password field missing")
        XCTAssertNotNil(TVUI.focusElement(app, identifier: "source-editor-cancel", groups: [(.down, 14)]))
        TVUI.assertEveryControlIsLabeled(app, minimum: 4)
        TVUI.attach(self, "testEditorCancelReturnsFocusToTheSameRow-xtream")
        closeEditor(app)
    }

    func testRowMenuOffersSourceActions() throws {
        let app = TVUI.launch(["-SpotterInitialTab", "sources"])
        XCTAssertTrue(TVUI.element(app, "source-row.0").waitForExistence(timeout: 10))
        XCTAssertNotNil(TVUI.focus(in: app, groups: [(.down, 6), (.up, 6)]) { _ in TVUI.focusedRow(app, prefix: "source-row.")?.identifier == "source-row.0" })
        XCUIRemote.shared.press(.select, forDuration: 1.5)
        let items: [(String, String)] = [
            ("Refresh Now", "arrow.clockwise"), ("Turn Off", "pause.circle"), ("Edit", "pencil"), ("Delete", "trash"),
        ]
        for (title, symbol) in items {
            XCTAssertTrue(TVUI.menuItem(app, title, symbol: symbol).waitForExistence(timeout: 5), "menu item \(title) missing")
        }
        TVUI.attach(self, "testRowMenuOffersSourceActions-menu")
        TVUI.press(.menu)
        let gone = NSPredicate(format: "exists == false")
        expectation(for: gone, evaluatedWith: TVUI.menuItem(app, "Delete", symbol: "trash"))
        waitForExpectations(timeout: 5)
        XCTAssertEqual(TVUI.focusedRow(app, prefix: "source-row.")?.identifier, "source-row.0", "focus did not return to the row")
    }

    func testDeleteAsksFirstAndCancelKeepsTheSource() throws {
        let app = TVUI.launch(["-SpotterInitialTab", "sources"])
        XCTAssertTrue(TVUI.element(app, "source-row.0").waitForExistence(timeout: 10))
        let before = rowCount(app)
        XCTAssertGreaterThanOrEqual(before, 2)
        XCTAssertNotNil(TVUI.focus(in: app, groups: [(.down, 6), (.up, 6)]) { _ in TVUI.focusedRow(app, prefix: "source-row.")?.identifier == "source-row.0" })
        XCUIRemote.shared.press(.select, forDuration: 1.5)
        XCTAssertNotNil(TVUI.focusMenuItem(app, "Delete", symbol: "trash"), "Delete item unreachable")
        TVUI.press(.select)
        XCTAssertTrue(deleteTitle(app).waitForExistence(timeout: 5), "confirmation missing")
        TVUI.attach(self, "testDeleteAsksFirstAndCancelKeepsTheSource-dialog")
        XCTAssertEqual(TVUI.focused(in: app).label, "Cancel", "Cancel must be focused first")
        TVUI.press(.select)
        let gone = NSPredicate(format: "exists == false")
        expectation(for: gone, evaluatedWith: deleteTitle(app))
        waitForExpectations(timeout: 5)
        XCTAssertEqual(rowCount(app), before, "Cancel must keep every source")
    }

    /// Q7 / review addendum P2 (1): a failed submission keeps the editor open with the exact validation message visible; Cancel is
    /// still reachable, closes the editor and nothing was saved. Demo mode: the address fails validation before any network.
    func testInvalidAddressShowsTheErrorAndCancelStillCloses() throws {
        let app = TVUI.launch(["-SpotterEmptyLibrary", "-SpotterInitialTab", "sources"])
        XCTAssertTrue(app.staticTexts["No sources yet"].waitForExistence(timeout: 10))
        XCTAssertTrue(TVUI.typePlaylistURL(app, "not a url"))
        XCTAssertNotNil(TVUI.focusElement(app, identifier: "source-editor-add", groups: [(.down, 8), (.up, 8)]), "Add unreachable")
        XCTAssertTrue(TVUI.element(app, "source-editor-add").isEnabled, "Add must be enabled for a nonblank address")
        TVUI.press(.select)
        let message = "Enter a full address, like http://example.com:8080."
        let error = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", message)).firstMatch
        XCTAssertTrue(error.waitForExistence(timeout: 5), "the validation error is not visible")
        XCTAssertTrue(TVUI.element(app, "source-editor-cancel").exists, "the editor closed after a failed submission")
        TVUI.attach(self, "testInvalidAddressShowsTheErrorAndCancelStillCloses-error")
        closeEditor(app)
        XCTAssertTrue(app.staticTexts["No sources yet"].exists)
        XCTAssertEqual(rowCount(app), 0, "no source may be added")
    }
}
