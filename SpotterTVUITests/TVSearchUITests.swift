import XCTest

/// Phase 7D Task 12: the Search tab in demo mode. Every launch passes `-SpotterNoLogos`, so the run makes no ESPN logo request
/// (the demo channels carry none either). Every wait is bounded; focus moves with bounded presses.
@MainActor final class TVSearchUITests: XCTestCase {
    override func setUp() async throws { continueAfterFailure = false }

    private static let searchArguments = ["-SpotterNoLogos", "-SpotterPhase5Demo", "search", "-SpotterInitialTab", "search"]

    private func labelContains(_ app: XCUIApplication, _ text: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    func testPrefilledQueryShowsResults() throws {
        let app = TVUI.launch(Self.searchArguments)
        XCTAssertTrue(labelContains(app, "Cavaliers").waitForExistence(timeout: 10), "no Cavaliers result for the prefilled query")
        XCTAssertTrue(TVUI.element(app, "search-channel.0").waitForExistence(timeout: 10), "no channel result")
        TVUI.assertEveryControlIsLabeled(app, minimum: 3)
        TVUI.attach(self, "testPrefilledQueryShowsResults")
    }

    /// The row's channel is the one that plays: the player's title is that channel's name, and Menu returns focus to that row.
    /// (Demo engine: a UI path, not validation proof; the real pipeline is the gated joined flow.)
    func testChannelRowPlaysThatChannel() throws {
        let app = TVUI.launch(Self.searchArguments)
        XCTAssertTrue(TVUI.element(app, "search-channel.0").waitForExistence(timeout: 10), "no channel result")
        XCTAssertNotNil(TVUI.focus(in: app, groups: [(.down, 12), (.up, 12)]) {
            _ in TVUI.focusedRow(app, prefix: "search-channel.")?.identifier == "search-channel.0"
        }, "search-channel.0 never took focus")
        let label = try XCTUnwrap(TVUI.focusedRow(app, prefix: "search-channel.")?.label)
        let name = try XCTUnwrap(label.components(separatedBy: ", ").first)
        TVUI.press(.select)
        let player = TVUI.element(app, "tv-player")
        XCTAssertTrue(player.waitForExistence(timeout: 5), "the player did not appear")
        let title = player.descendants(matching: .any).matching(NSPredicate(format: "label == %@", name)).firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 3), "the player does not show the selected channel '\(name)'")
        TVUI.press(.menu)
        let gone = NSPredicate(format: "exists == false")
        expectation(for: gone, evaluatedWith: player)
        waitForExpectations(timeout: 5)
        let deadline = Date().addingTimeInterval(5)
        while TVUI.focusedRow(app, prefix: "search-channel.")?.label != label && Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.3))
        }
        XCTAssertEqual(TVUI.focusedRow(app, prefix: "search-channel.")?.label, label, "focus did not return to the selected channel row")
    }

    /// The team row has two separate focus stops (the link, then the star). Selecting the star toggles the favorite and never
    /// opens the game; its focused look differs from its unfocused look (V-ST).
    func testTeamStarTogglesFavoriteWithoutOpeningTheGame() throws {
        let app = TVUI.launch(Self.searchArguments)
        let star = TVUI.element(app, "search-team-star.0")
        XCTAssertTrue(star.waitForExistence(timeout: 10), "no team star")
        let unfocused = star.screenshot().pngRepresentation
        let beforeLabel = star.label
        // Stop 1: the team's link (focus reaches a team row without being on the star).
        XCTAssertNotNil(TVUI.focus(in: app, groups: [(.down, 4)]) {
            $0.identifier != "search-team-star.0" && abs($0.frame.midY - star.frame.midY) < 80
        }, "the team link never took focus")
        // Stop 2: the star, one press right.
        TVUI.press(.right)
        TVUI.attachTree(self, app, "star-after-right-tree")
        TVUI.attach(self, "star-after-right")
        XCTAssertEqual(TVUI.focused(in: app).identifier, "search-team-star.0", "Right from the link did not reach the star")
        let focused = star.screenshot().pngRepresentation
        XCTAssertNotEqual(unfocused, focused, "the focused star looks the same as the unfocused star")
        TVUI.attach(self, "testTeamStarTogglesFavoriteWithoutOpeningTheGame-focused")
        TVUI.press(.select)
        let flipped = NSPredicate(format: "label != %@", beforeLabel)
        expectation(for: flipped, evaluatedWith: star)
        waitForExpectations(timeout: 5)
        XCTAssertTrue(star.label.hasPrefix(beforeLabel.hasPrefix("Favorite") ? "Unfavorite" : "Favorite"), "label did not flip: '\(star.label)'")
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Watch, '")).firstMatch.exists, "the game page opened")
        XCTAssertTrue(star.exists)
        TVUI.attach(self, "testTeamStarTogglesFavoriteWithoutOpeningTheGame-toggled")
    }

    /// V-KB / Q4 probe for Search (separate from the Sources editor): the tvOS keyboard types into the Search field, the query
    /// binds to the model, and results change.
    func testTypingInTheSearchFieldChangesResults() throws {
        let app = TVUI.launch(["-SpotterNoLogos", "-SpotterInitialTab", "search"])
        XCTAssertTrue(app.staticTexts["Search teams, games, channels"].waitForExistence(timeout: 10) || TVUI.searchField(app).waitForExistence(timeout: 10))
        XCTAssertFalse(labelContains(app, "Cavaliers").exists, "results before any typing")
        XCTAssertTrue(TVUI.typeIntoSearch(self, app, "Cavaliers"))
        TVUI.attach(self, "testTypingInTheSearchFieldChangesResults-typed")
        XCTAssertEqual(TVUI.searchField(app).value as? String, "Cavaliers", "the field did not take the typed text")
        XCTAssertTrue(labelContains(app, "Cavaliers").waitForExistence(timeout: 8), "typing did not produce results")
    }
}
