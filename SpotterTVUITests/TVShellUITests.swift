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
}
