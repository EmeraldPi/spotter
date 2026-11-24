import XCTest

@MainActor final class TVGamesUITests: XCTestCase {
    override func setUp() async throws { continueAfterFailure = false }

    private func elements(_ app: XCUIApplication, labelContaining text: String) -> XCUIElementQuery {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text))
    }

    /// Moves focus from the tab bar down into the Featured row, then left to its first (live) hero card.
    private func focusFirstHeroCard(_ app: XCUIApplication) -> XCUIElement? {
        guard TVUI.focus(in: app, groups: [(.down, 8)], where: { $0.identifier.hasPrefix("hero.") }) != nil else { return nil }
        return TVUI.focus(in: app, groups: [(.left, 3)]) { $0.identifier == "hero.\(TVUI.liveGameID)" }
    }

    func testDayButtonsSwitchOnClickNotOnFocus() throws {
        let app = TVUI.launch(["-SpotterInitialTab", "games"])
        XCTAssertTrue(app.buttons["Tomorrow"].waitForExistence(timeout: 10))
        // From the tab bar: down enters the content, up reaches the header row, right moves Today -> Tomorrow.
        var entered = false
        var trail: [String] = []
        let tomorrow = TVUI.navigate(in: app, maxSteps: 6) { element in
            trail.append(element.label)
            switch element.label {
            case "Tomorrow": return nil
            case "Today": return .right
            default:
                if !entered { entered = true; return .down }
                return .up
            }
        }
        XCTAssertNotNil(tomorrow, "could not focus the Tomorrow button; focus trail: \(trail)")
        TVUI.attach(self, "testDayButtonsSwitchOnClickNotOnFocus-focused")
        // Focus alone changed nothing: the tomorrow-only card is absent and Today is still the selected day.
        XCTAssertEqual(elements(app, labelContaining: TVUI.tomorrowGameFragment).count, 0)
        XCTAssertTrue(app.buttons["Today"].isSelected, "Today lost its selected trait on focus")
        TVUI.press(.select)
        XCTAssertTrue(elements(app, labelContaining: TVUI.tomorrowGameFragment).firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Tomorrow"].isSelected)
        TVUI.attach(self, "testDayButtonsSwitchOnClickNotOnFocus-clicked")
        // Then onto a filter chip (its lift must not be clipped; read in the attachment): down to the league header,
        // up again lands on the chips row, which is a full-width focus section.
        var chipTrail: [String] = []
        let chip = TVUI.navigate(in: app, maxSteps: 4) { element in
            chipTrail.append(element.label)
            if ["Live", "Soccer"].contains(element.label) { return nil }
            return chipTrail.count == 1 ? .down : .up
        }
        XCTAssertNotNil(chip, "no filter chip took focus; trail: \(chipTrail)")
        TVUI.attach(self, "testDayButtonsSwitchOnClickNotOnFocus-chip-focused")
    }

    func testDownMovesBetweenRowsAndRightWithinARow() throws {
        let app = TVUI.launch(["-SpotterInitialTab", "games"])
        XCTAssertTrue(app.tabBars.buttons["Games"].waitForExistence(timeout: 10))
        let hero = focusFirstHeroCard(app)
        XCTAssertNotNil(hero, "no hero card took focus")
        TVUI.attach(self, "testDownMovesBetweenRowsAndRightWithinARow-hero")
        // The league header is a focus stop between the Featured row and its cards.
        TVUI.press(.down)
        let header = TVUI.focused(in: app)
        XCTAssertTrue(header.label.hasSuffix(" games") || header.label.hasSuffix(" game"), "down did not land on the league header: \(header.label)")
        TVUI.press(.down)
        let first = TVUI.snapshot(in: app)
        XCTAssertTrue(first.identifier.hasPrefix("card."), "down did not land on a league-row card: \(first.identifier)")
        TVUI.attach(self, "testDownMovesBetweenRowsAndRightWithinARow-first-card")
        TVUI.press(.right)
        let second = TVUI.snapshot(in: app)
        XCTAssertTrue(second.identifier.hasPrefix("card."), "right did not stay on a card: \(second.identifier)")
        XCTAssertNotEqual(second.identifier, first.identifier)
        XCTAssertEqual(second.frame.minY, first.frame.minY, accuracy: 4, "right left the row")
        XCTAssertGreaterThan(second.frame.minX, first.frame.minX)
        TVUI.attach(self, "testDownMovesBetweenRowsAndRightWithinARow-second-card")
    }

    func testLongPressOnACardOffersFavoriteItems() throws {
        let app = TVUI.launch(["-SpotterInitialTab", "games"])
        XCTAssertTrue(app.tabBars.buttons["Games"].waitForExistence(timeout: 10))
        let hero = focusFirstHeroCard(app)
        XCTAssertNotNil(hero, "no hero card took focus")
        let before = TVUI.focused(in: app).identifier
        XCUIRemote.shared.press(.select, forDuration: 1.5)
        // Context-menu items surface as cells whose child carries the label, so query any element type.
        let item = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", "★ Favorite ")).firstMatch
        XCTAssertTrue(item.waitForExistence(timeout: 5), "no favorite item in the context menu")
        TVUI.attach(self, "testLongPressOnACardOffersFavoriteItems-menu")
        TVUI.press(.menu)
        XCTAssertTrue(item.waitForNonExistence(timeout: 5), "Menu did not dismiss the context menu")
        XCTAssertEqual(TVUI.focused(in: app).identifier, before, "focus did not return to the same card")
        TVUI.attach(self, "testLongPressOnACardOffersFavoriteItems-dismissed")
    }

    func testCardOpensTheGamePage() throws {
        let app = TVUI.launch(["-SpotterInitialTab", "games"])
        XCTAssertTrue(app.tabBars.buttons["Games"].waitForExistence(timeout: 10))
        XCTAssertNotNil(focusFirstHeroCard(app), "the live demo game's hero card never took focus")
        TVUI.press(.select)
        XCTAssertTrue(app.staticTexts["National Basketball Association"].waitForExistence(timeout: 10), "no league name on the game page")
        let favorite = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@ OR label BEGINSWITH %@", "Favorite ", "Unfavorite "))
        XCTAssertGreaterThan(favorite.count, 0, "no favorite header buttons")
        TVUI.attach(self, "testCardOpensTheGamePage")
    }
}
