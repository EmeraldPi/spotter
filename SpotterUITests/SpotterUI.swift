import XCTest

/// Shared helpers for the iOS single-player UI tests. Every wait is bounded; nothing loops unboundedly.
/// Mirrors `SpotterTVUITests/TVUI.swift` conventions for the touch-driven player.
@MainActor enum SpotterUI {
    /// Launches Spotter with "-SpotterDemoContent" prepended to `arguments`.
    static func launch(_ arguments: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-SpotterDemoContent"] + arguments
        app.launch()
        return app
    }

    /// Taps `control`, revealing the chrome first when it has faded: a tap on a hidden control reaches the
    /// video and only reveals, so retry once after a video-surface tap. Bounded; fails when the picker never opens.
    static func openPicker(
        _ test: XCTestCase, _ app: XCUIApplication, control: String, picker: String, timeout: TimeInterval = 5
    ) {
        let button = app.buttons[control]
        XCTAssertTrue(button.waitForExistence(timeout: 10), "the \(control) control never appeared")
        button.tap()
        if app.descendants(matching: .any)[picker].waitForExistence(timeout: timeout) { return }
        // The chrome had faded: the first tap only revealed it. Tap the video and try once more.
        video(app).tap()
        XCTAssertTrue(
            button.waitForExistence(timeout: 3), "the \(control) control did not come back after revealing")
        button.tap()
        XCTAssertTrue(
            app.descendants(matching: .any)[picker].waitForExistence(timeout: timeout),
            "the \(picker) picker never opened")
    }

    /// A point on the video surface away from the centered status content: the black toggle layer sits behind
    /// everything and the centered overlay swallows taps, so tap high instead of dead centre.
    static func video(_ app: XCUIApplication) -> XCUICoordinate {
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2))
    }

    /// Polls until `element`'s accessibility value equals `expected` (bounded); fails otherwise.
    static func waitForValue(
        _ element: XCUIElement, _ expected: String, timeout: TimeInterval, _ message: String,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        let deadline = Date().addingTimeInterval(timeout)
        while (element.value as? String) != expected && Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        }
        XCTAssertEqual(element.value as? String, expected, message, file: file, line: line)
    }

    /// Attaches a screenshot named `<test>-<step>` that is kept in the result bundle.
    static func attach(_ test: XCTestCase, _ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        test.add(attachment)
    }
}
