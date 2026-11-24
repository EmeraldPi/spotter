import XCTest

@MainActor final class TVShellUITests: XCTestCase {
    override func setUp() async throws { continueAfterFailure = false }

    /// Characterization of the system tab bar (no product code to turn it red): focus starts on the selected tab and Right moves it.
    func testRemoteMovesFocusAcrossTabs() {
        let app = TVUI.launch(["-SpotterInitialTab", "games"])
        XCTAssertTrue(app.tabBars.buttons["Games"].waitForExistence(timeout: 10))
        TVUI.attach(self, "testRemoteMovesFocusAcrossTabs-before")
        XCTAssertEqual(TVUI.focused(in: app).label, "Games")
        TVUI.press(.right)
        XCTAssertEqual(TVUI.focused(in: app).label, "Multiview")
        TVUI.attach(self, "testRemoteMovesFocusAcrossTabs-after")
    }

    /// The system tab bar lists all five tabs, including the role-search tab.
    func testTabBarListsFiveTabs() {
        let app = TVUI.launch(["-SpotterInitialTab", "games"])
        XCTAssertTrue(app.tabBars.buttons["Games"].waitForExistence(timeout: 10))
        for title in ["Games", "Multiview", "Sources", "Settings", "Search"] {
            XCTAssertTrue(app.tabBars.buttons[title].exists, "missing tab \(title)")
        }
        TVUI.attach(self, "testTabBarListsFiveTabs")
    }
}
