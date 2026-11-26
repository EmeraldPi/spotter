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

}
