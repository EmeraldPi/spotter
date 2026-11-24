import XCTest

/// Shared helpers for the remote-driven UI tests. Every wait is bounded; nothing loops unboundedly.
@MainActor enum TVUI {
    static let liveGameID = "401910007"   // pinned by TVDemoFixtureTests (Task 5)

    /// Launches SpotterTV with "-SpotterDemoContent" prepended to `arguments`.
    static func launch(_ arguments: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-SpotterDemoContent"] + arguments
        app.launch()
        return app
    }

    /// Sends the remote button `times` times, letting focus settle (bounded 0.4 s) after each press.
    static func press(_ button: XCUIRemote.Button, times: Int = 1) {
        for _ in 0..<times {
            XCUIRemote.shared.press(button)
            RunLoop.current.run(until: Date().addingTimeInterval(0.4))
        }
    }

    /// The element whose `hasFocus` is true. Waits up to 5 s for exactly one; fails with the count otherwise.
    static func focused(in app: XCUIApplication) -> XCUIElement {
        let query = app.descendants(matching: .any).matching(NSPredicate(format: "hasFocus == true"))
        let deadline = Date().addingTimeInterval(5)
        while query.count != 1 && Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        }
        XCTAssertEqual(query.count, 1, "expected exactly one focused element, found \(query.count)")
        return query.element(boundBy: 0)
    }

    /// Attaches a screenshot named `<test>-<step>` that is kept in the result bundle.
    static func attach(_ test: XCTestCase, _ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        test.add(attachment)
    }
}
