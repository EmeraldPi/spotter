import XCTest

/// Shared helpers for the remote-driven UI tests. Every wait is bounded; nothing loops unboundedly.
@MainActor enum TVUI {
    static let liveGameID = "401910007"   // pinned by TVDemoFixtureTests (Task 5)
    /// The first tomorrow game of the demo slate and the part of its card summary that is tomorrow-only
    /// (competitor short names); both are pinned by `TVDemoFixtureTests.tomorrowDemoGameIsStable`.
    static let tomorrowGameID = "401861196"
    static let tomorrowGameFragment = "Romania"
    /// A demo game none of the demo channels show; pinned by `TVDemoFixtureTests.noMatchDemoGameIsStable`.
    static let noMatchGameID = "401910006"
    /// The first kind of the live game with >= 2 rows (its row 1 is not the best channel); pinned by
    /// `TVDemoFixtureTests.liveGameHasANonBestRow`. Row 1 is "ABC HD"; the best row (Watch) is "ESPN FHD".
    static let multiRowKind = "broadcast"
    static let nonBestChannel = "ABC HD"
    /// `SearchPrefill.query(for:)` of the no-match game; pinned by `TVGameStreamsTests.noMatchGameSearchPrefillIsPinned`.
    static let noMatchSearchQuery = "Jazz Clippers"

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

    /// The focused element's label, or "" while nothing is focused (a transition); never fails the test.
    static func focusedLabelOrEmpty(in app: XCUIApplication) -> String {
        let query = app.descendants(matching: .any).matching(NSPredicate(format: "hasFocus == true"))
        return query.count == 1 ? query.element(boundBy: 0).label : ""
    }

    /// Moves focus with bounded presses until `isTarget` holds for the focused element. Each group is
    /// `(button, maxPresses)`, tried in order. Returns the focused element on success, nil when the budget is spent.
    static func focus(
        in app: XCUIApplication, groups: [(XCUIRemote.Button, Int)], where isTarget: (XCUIElement) -> Bool
    ) -> XCUIElement? {
        var element = focused(in: app)
        if isTarget(element) { return element }
        for (button, budget) in groups {
            for _ in 0..<budget {
                press(button)
                element = focused(in: app)
                if isTarget(element) { return element }
            }
        }
        return nil
    }

    /// A value copy of the focused element. `XCUIElement` queries re-resolve lazily, so compare snapshots, not elements.
    struct FocusSnapshot: Equatable {
        let identifier: String
        let label: String
        let frame: CGRect
    }

    static func snapshot(in app: XCUIApplication) -> FocusSnapshot {
        let element = focused(in: app)
        return FocusSnapshot(identifier: element.identifier, label: element.label, frame: element.frame)
    }

    /// Moves focus one bounded press at a time: `next` maps the focused element to the next button, or nil when
    /// the target is reached. Returns the focused element on success, nil when `maxSteps` presses were not enough.
    static func navigate(
        in app: XCUIApplication, maxSteps: Int = 8, next: (XCUIElement) -> XCUIRemote.Button?
    ) -> XCUIElement? {
        for _ in 0..<maxSteps {
            let element = focused(in: app)
            guard let button = next(element) else { return element }
            press(button)
        }
        let element = focused(in: app)
        return next(element) == nil ? element : nil
    }

    /// Attaches a screenshot named `<test>-<step>` that is kept in the result bundle.
    static func attach(_ test: XCTestCase, _ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        test.add(attachment)
    }

    // MARK: Multiview (Task 9)

    /// Attaches the accessibility tree as text (diagnosis for a failed navigation).
    static func attachTree(_ test: XCTestCase, _ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(string: app.debugDescription)
        attachment.name = name
        attachment.lifetime = .keepAlways
        test.add(attachment)
    }

    /// The trail of the last `focusTile` search, for failure messages.
    static var lastTrail = ""

    static func tile(_ app: XCUIApplication, _ index: Int) -> XCUIElement {
        app.descendants(matching: .any)["multiview-tile.\(index)"]
    }

    /// Moves focus (bounded) until `multiview-tile.<index>` has it: Down from the tab bar, then sideways within the tiles.
    static func focusTile(_ app: XCUIApplication, index: Int) -> XCUIElement? {
        var trail: [String] = []
        defer { lastTrail = trail.joined(separator: " > ") }
        return focus(in: app, groups: [(.down, 3), (.right, 2), (.left, 2), (.up, 2)]) {
            trail.append($0.identifier.isEmpty ? $0.label : $0.identifier)
            return $0.identifier == "multiview-tile.\(index)"
        }
    }

    /// The SF Symbol names of the tile menu's items. A menu item is a label-less cell whose child `Other` carries the title
    /// as its label and the symbol as its identifier (7B A2), so a symbol + title pair cannot match a navigation title or a button.
    enum TileMenuSymbol {
        static let swap = "arrow.left.arrow.right"
        static let remove = "xmark"
        static let retry = "arrow.clockwise"
        static let tryNext = "forward.end"
    }

    static func menuItem(_ app: XCUIApplication, _ title: String, symbol: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: symbol).matching(NSPredicate(format: "label == %@", title)).firstMatch
    }

    /// Focuses the open context menu's item `title`: the focused non-button cell that contains the titled element.
    static func focusMenuItem(_ app: XCUIApplication, _ title: String, symbol: String) -> XCUIElement? {
        focus(in: app, groups: [(.down, 3), (.up, 3)]) {
            let item = menuItem(app, title, symbol: symbol)
            return $0.elementType != .button && item.exists && $0.frame.contains(CGPoint(x: item.frame.midX, y: item.frame.midY))
        }
    }

    /// The row element (identifier beginning with `prefix`) that sits inside the focused cell. A focused list cell is
    /// label-less/identifier-less, so rows are addressed through their scoped descendant (7B A2, review A2).
    static func focusedRow(_ app: XCUIApplication, prefix: String) -> XCUIElement? {
        let cell = focused(in: app)
        if cell.identifier.hasPrefix(prefix) { return cell }
        let rows = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", prefix))
        for index in 0..<rows.count {
            let row = rows.element(boundBy: index)
            if cell.frame.contains(CGPoint(x: row.frame.midX, y: row.frame.midY)) { return row }
        }
        return nil
    }
}
