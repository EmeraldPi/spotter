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
    /// The Featured row and the first league row of the Today feed, in order (pinned by `TVRowEndFixtureTests`): the carousel-end tests
    /// must reach the LAST id of each by pressing Right.
    static let featuredGameIDs = ["401910007", "401929763", "401910006"]
    static let firstLeagueRowGameIDs = ["401910006", "401910005", "401910002", "401910003", "401910004", "401910007"]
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

    // MARK: Phase 7D (Sources, Search, Settings, About, Diagnostics)

    /// Launches SpotterTV with exactly `arguments`: no demo flag, so production Sources, Keychain, cache, matching, live
    /// runtime and validation run (Phase 7D loopback). Pair it with `-SpotterOfflineSchedule` so ESPN is never contacted.
    static func launchProduction(_ arguments: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = arguments
        app.launch()
        return app
    }

    static func element(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any)[identifier]
    }

    /// Elements whose identifier begins with `prefix` (rows are addressed by identifier, never by position in a query).
    static func elements(_ app: XCUIApplication, identifierPrefix prefix: String) -> XCUIElementQuery {
        app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", prefix))
    }

    /// The accessibility label of `element` or, when it is empty, of the first labelled descendant that lies inside it.
    /// A list cell can have an empty wrapper label with a labelled, actionable descendant (`focusedRow`/`menuItem`).
    private static func actionableLabel(_ element: XCUIElement, in app: XCUIApplication) -> String {
        if !element.label.isEmpty { return element.label }
        let frame = element.frame
        let inner = app.descendants(matching: .any).matching(NSPredicate(format: "label != ''"))
        for index in 0..<min(inner.count, 80) {
            let candidate = inner.element(boundBy: index)
            if frame.contains(CGPoint(x: candidate.frame.midX, y: candidate.frame.midY)) { return candidate.label }
        }
        return ""
    }

    /// LABEL SWEEP, not an AT audit (D10). Every visible actionable control must carry a semantic label (a text field may
    /// use its placeholder). Cells count only through their labelled descendant. Returns the number of controls checked and
    /// fails when fewer than `minimum` were found (a zero-hit sweep is vacuous), or when any is unlabelled.
    @discardableResult
    static func assertEveryControlIsLabeled(
        _ app: XCUIApplication, minimum: Int = 1, file: StaticString = #filePath, line: UInt = #line
    ) -> Int {
        var checked = 0
        var unlabeled: [String] = []
        let groups: [(String, XCUIElementQuery)] = [
            ("button", app.buttons), ("textField", app.textFields), ("secureTextField", app.secureTextFields),
            ("searchField", app.searchFields), ("switch", app.switches), ("link", app.links), ("cell", app.cells),
        ]
        for (kind, query) in groups {
            for element in query.allElementsBoundByIndex where element.exists && !element.frame.isEmpty {
                // Inert wrappers (a cell holding nothing labelled) are not actions; only labelled-or-not controls count.
                checked += 1
                var label = kind == "cell" ? actionableLabel(element, in: app) : element.label
                if label.isEmpty, kind.hasSuffix("Field") { label = element.placeholderValue ?? "" }
                if label.isEmpty { unlabeled.append("\(kind)@\(element.frame.integral)") }
            }
        }
        XCTAssertGreaterThanOrEqual(checked, minimum, "label sweep found \(checked) controls (< \(minimum)): vacuous", file: file, line: line)
        XCTAssertTrue(unlabeled.isEmpty, "unlabelled controls: \(unlabeled)", file: file, line: line)
        return checked
    }

    /// Presses Down (bounded) until `target` exists and has focus. Returns it on success.
    static func focusElement(
        _ app: XCUIApplication, identifier: String, groups: [(XCUIRemote.Button, Int)] = [(.down, 12), (.up, 12)]
    ) -> XCUIElement? {
        // A focused list/form cell has no identifier of its own: also match through its scoped descendant (focusedRow).
        focus(in: app, groups: groups) {
            $0.identifier == identifier || focusedRow(app, prefix: identifier)?.identifier == identifier
        } == nil ? nil : element(app, identifier)
    }

    /// Focuses the control whose label equals `label` (bounded).
    static func focusLabel(
        _ app: XCUIApplication, _ label: String, groups: [(XCUIRemote.Button, Int)] = [(.down, 12), (.up, 12)]
    ) -> XCUIElement? {
        focus(in: app, groups: groups) { $0.label == label }
    }

    /// Adds a playlist through the REAL Add Source editor with the tvOS keyboard (Branch A, V-KB passed): Add Source →
    /// Playlist URL → type → Menu (leaves the keyboard) → Add. Starts on the Sources tab with an empty library. Returns
    /// false (after recording why in the failure message) when any step cannot be reached; never retries unbounded.
    static func addPlaylist(_ app: XCUIApplication, url: String) -> Bool {
        guard focusLabel(app, "Add Source", groups: [(.down, 4)]) != nil else { XCTFail("Add Source never took focus"); return false }
        press(.select)
        let field = app.textFields["Playlist URL"]
        guard field.waitForExistence(timeout: 5) else { XCTFail("editor did not open"); return false }
        guard focus(in: app, groups: [(.down, 4), (.up, 2)], where: { $0.elementType == .textField }) != nil else {
            XCTFail("the URL field never took focus"); return false
        }
        press(.select)
        guard app.keyboards.firstMatch.waitForExistence(timeout: 5) else { XCTFail("keyboard did not present"); return false }
        app.typeText(url)
        press(.menu)
        guard (field.value as? String) == url else { XCTFail("the field did not take the typed URL"); return false }
        guard focusElement(app, identifier: "source-editor-add", groups: [(.down, 8), (.up, 8)]) != nil else {
            XCTFail("Add unreachable"); return false
        }
        guard element(app, "source-editor-add").isEnabled else { XCTFail("Add stayed disabled after typing"); return false }
        press(.select)
        return true
    }

    /// Waits up to `timeout` for `source-row.<index>` whose label contains `text`; returns the label (or "" on timeout).
    static func sourceRowLabel(_ app: XCUIApplication, index: Int, containing text: String, timeout: TimeInterval) -> String {
        let row = element(app, "source-row.\(index)")
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if row.exists, row.label.contains(text) { return row.label }
            RunLoop.current.run(until: Date().addingTimeInterval(0.5))
        }
        return ""
    }

    /// The Search tab's field (a `.searchable` field is a search field; an explicit `TextField` fallback is a text field).
    static func searchField(_ app: XCUIApplication) -> XCUIElement {
        let search = app.searchFields.firstMatch
        return search.exists ? search : app.textFields["Search teams, games, channels"]
    }

    /// Types `text` into the Search tab through the tvOS search keyboard. `.searchable` on tvOS shows the field as a non-focus
    /// target with an inline keyboard BELOW the tab bar, so focus enters the keyboard (Down from the tab bar) and `typeText`
    /// types through it. Probed separately from the Sources editor (a URL-field result says nothing about Search).
    static func typeIntoSearch(_ test: XCTestCase, _ app: XCUIApplication, _ text: String) -> Bool {
        let deadline = Date().addingTimeInterval(10)
        while !searchField(app).exists && Date() < deadline { RunLoop.current.run(until: Date().addingTimeInterval(0.3)) }
        guard searchField(app).exists else { attachTree(test, app, "no-search-field-tree"); XCTFail("no search field"); return false }
        guard focus(in: app, groups: [(.down, 2)], where: { $0.frame.minY > 110 }) != nil else {
            attach(test, "search-keyboard-not-focused"); attachTree(test, app, "search-keyboard-not-focused-tree")
            XCTFail("focus never entered the search keyboard"); return false
        }
        app.typeText(text)
        return true
    }

    /// Moves focus to the tab bar and selects the tab named `title` (focusing a tab selects it on tvOS).
    static func openTab(_ app: XCUIApplication, _ title: String) -> Bool {
        focus(in: app, groups: [(.up, 6), (.left, 5), (.right, 5)], where: { $0.label == title }) != nil
    }

    /// Opens the add editor from the empty Sources state, focuses the Playlist URL field and types `text` (Branch A keyboard).
    /// Leaves the editor open with Add still to be pressed. Returns false (after failing) when a step cannot be reached.
    static func typePlaylistURL(_ app: XCUIApplication, _ text: String) -> Bool {
        guard focusLabel(app, "Add Source", groups: [(.down, 4)]) != nil else { XCTFail("Add Source never took focus"); return false }
        press(.select)
        let field = app.textFields["Playlist URL"]
        guard field.waitForExistence(timeout: 5) else { XCTFail("editor did not open"); return false }
        guard focus(in: app, groups: [(.down, 4), (.up, 2)], where: { $0.elementType == .textField }) != nil else { XCTFail("field never took focus"); return false }
        press(.select)
        guard app.keyboards.firstMatch.waitForExistence(timeout: 5) else { XCTFail("keyboard did not present"); return false }
        app.typeText(text)
        press(.menu)
        guard (field.value as? String) == text else { XCTFail("field did not take the typed text"); return false }
        return true
    }
}
