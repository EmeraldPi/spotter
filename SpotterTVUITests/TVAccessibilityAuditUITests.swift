import XCTest

/// Phase 7E Task 15 (V-AU): one audit test per screen. Each launches the flags the screen's 7A-7D tests use, reaches the screen
/// with bounded moves, and calls `TVAudit.check`: the REAL `performAccessibilityAudit` (raw issues attached before filtering),
/// proof that the fixture's expected controls are exposed, the label sweep, and - only when the audit was system-only or
/// unsupported - the bounded focus-reachability fallback. The per-screen verdicts are recorded in the verification record.
@MainActor final class TVAccessibilityAuditUITests: XCTestCase {
    override func setUp() async throws { continueAfterFailure = false }

    private func appears(_ app: XCUIApplication, _ identifierOrLabel: String, timeout: TimeInterval = 10) -> Bool {
        app.descendants(matching: .any).matching(
            NSPredicate(format: "identifier == %@ OR label == %@ OR label BEGINSWITH %@", identifierOrLabel, identifierOrLabel, identifierOrLabel)
        ).firstMatch.waitForExistence(timeout: timeout)
    }

    private func settle(_ seconds: TimeInterval = 1) { RunLoop.current.run(until: Date().addingTimeInterval(seconds)) }

    // MARK: Games, game page

    func testAuditGames() throws {
        let app = TVUI.launch(["-SpotterInitialTab", "games"])
        XCTAssertTrue(app.tabBars.buttons["Games"].waitForExistence(timeout: 10))
        XCTAssertNotNil(TVUI.focus(in: app, groups: [(.down, 8)]) { $0.identifier.hasPrefix("hero.") }, "no hero card took focus")
        TVAudit.check(
            self, app, screen: "games", controls: ["Today", "Tomorrow", "hero.\(TVUI.liveGameID)", "Games", "Multiview", "Sources", "Settings", "Search"],
            reach: ["Tomorrow", "hero."], sweepMinimum: 5)
    }

    func testAuditGamePage() throws {
        let app = TVUI.launch(["-SpotterOpenGame", TVUI.liveGameID])
        XCTAssertTrue(appears(app, "Watch, "), "game page did not load")
        XCTAssertTrue(TVUI.focused(in: app).label.hasPrefix("Watch, "), "Watch did not start focused")
        TVAudit.check(
            self, app, screen: "game-page", controls: ["Watch, ", "Broadcast · ", "Guide · ", "Name · ", "stream-row.\(TVUI.multiRowKind).0"],
            reach: ["stream-row.\(TVUI.multiRowKind).1", "Broadcast · "], sweepMinimum: 4)
    }

    // MARK: Player

    func testAuditPlayer() throws {
        let app = TVUI.launch(["-SpotterPlaybackDemo", "single"])
        XCTAssertTrue(TVUI.element(app, "tv-player").waitForExistence(timeout: 10), "the player did not appear")
        // Controls must be VISIBLE before the audit (they hide after 4 s): establish them, and focus one so the chrome is fresh.
        XCTAssertTrue(app.buttons["Close player"].waitForExistence(timeout: 5), "player controls are not shown")
        for name in ["Close player", "Stream information", "Add to Multiview", "Pause", "Mute"] {
            XCTAssertTrue(app.buttons[name].exists, "player control '\(name)' is not visible before the audit")
        }
        // The audit runs while the chrome fades (4 s quiet window): reset the window just before it, and record afterwards whether the
        // controls survived. Controls are verified BEFORE the audit; "still shown after" is recorded, not required (it is time-bound).
        TVUI.press(.right)
        XCTAssertTrue(app.buttons["Close player"].exists, "player controls are not shown right before the audit")
        let verdict = TVAudit.check(
            self, app, screen: "player",
            controls: ["Close player", "Stream information", "Add to Multiview", "Pause", "Mute", "tv-player"],
            reach: ["Close player", "Pause"], sweepMinimum: 4, controlsAfterAudit: false)
        let after = XCTAttachment(string: "player controls shown after the audit: \(app.buttons["Close player"].exists); verdict \(verdict)")
        after.name = "audit-player-controls-after"
        after.lifetime = .keepAlways
        add(after)
    }

    // MARK: Multiview

    func testAuditMultiviewFour() throws {
        let app = TVUI.launch(["-SpotterInitialTab", "multiview", "-SpotterMultiviewDemo", "four"])
        XCTAssertTrue(TVUI.tile(app, 3).waitForExistence(timeout: 10), "four tiles never appeared")
        XCTAssertNotNil(TVUI.focusTile(app, index: 0), "tile 0 never took focus; \(TVUI.lastTrail)")
        let tiles = (0..<4).map { "multiview-tile.\($0)" }
        TVAudit.check(self, app, screen: "multiview-four", controls: tiles + ["Stop All", "Grid", "Focus"], reach: tiles, sweepMinimum: 4)
        // Production tile readout: label + value (the DEBUG highlight oracle is not what a user hears).
        XCTAssertEqual(TVUI.tile(app, 0).value as? String, "Audio selected")
        XCTAssertEqual(TVUI.tile(app, 1).value as? String, "Muted")
        XCTAssertTrue(TVUI.tile(app, 0).label.hasPrefix("Demo Sports 1, "), "tile readout: \(TVUI.tile(app, 0).label)")
    }

    func testAuditMultiviewEmpty() throws {
        let app = TVUI.launch(["-SpotterInitialTab", "multiview"])
        XCTAssertTrue(TVUI.element(app, "No streams in Multiview").waitForExistence(timeout: 10))
        XCTAssertNotNil(TVUI.focus(in: app, groups: [(.down, 3)]) { $0.label == "Browse Games" }, "Browse Games never took focus")
        TVAudit.check(self, app, screen: "multiview-empty", controls: ["No streams in Multiview", "Browse Games"], reach: ["Browse Games"], sweepMinimum: 1)
    }

    func testAuditChooser() throws {
        let app = TVUI.launch(["-SpotterInitialTab", "multiview", "-SpotterMultiviewDemo", "replacement"])
        XCTAssertTrue(app.staticTexts["Incoming: Demo Sports 5"].waitForExistence(timeout: 10), "no chooser")
        XCTAssertEqual(TVUI.focusedRow(app, prefix: "replace-choice.")?.identifier, "replace-choice.0", "chooser did not start on the first Replace row")
        TVAudit.check(
            self, app, screen: "chooser", controls: ["Multiview Is Full", "Incoming: Demo Sports 5", "replace-choice.0", "Cancel"],
            reach: ["Cancel", "replace-choice.0"], sweepMinimum: 3)
        // Focus landing after Menu from the root: the tiles.
        TVUI.press(.menu)
        XCTAssertTrue(TVUI.tile(app, 3).waitForExistence(timeout: 5))
        XCTAssertTrue(TVUI.focused(in: app).identifier.hasPrefix("multiview-tile.") || TVUI.focusedLabelOrEmpty(in: app) == "Multiview",
                      "focus after Menu is '\(TVUI.focusedLabelOrEmpty(in: app))'")
        TVUI.attach(self, "chooser-after-menu-landing")
    }

    func testAuditSwapPicker() throws {
        let app = TVUI.launch(["-SpotterInitialTab", "multiview", "-SpotterMultiviewDemo", "swap"])
        XCTAssertTrue(TVUI.element(app, "swap-cancel").waitForExistence(timeout: 10), "the swap picker did not open")
        TVAudit.check(self, app, screen: "swap-picker", controls: ["swap-cancel", "Swap Stream"], reach: ["swap-cancel"], sweepMinimum: 2)
    }

    // MARK: Sources and the two editors

    func testAuditSources() throws {
        let app = TVUI.launch(["-SpotterInitialTab", "sources"])
        XCTAssertTrue(TVUI.element(app, "source-row.0").waitForExistence(timeout: 10))
        TVAudit.check(self, app, screen: "sources", controls: ["source-row.0", "source-row.1", "Add Source"], reach: ["source-row.1", "Add Source"], sweepMinimum: 3)
    }

    func testAuditEditorM3U() throws {
        let app = TVUI.launch(["-SpotterEmptyLibrary", "-SpotterInitialTab", "sources", "-SpotterOpenSourceEditor", "add"])
        XCTAssertTrue(TVUI.element(app, "source-editor-cancel").waitForExistence(timeout: 10), "the add editor did not open")
        TVAudit.check(
            self, app, screen: "editor-m3u", controls: ["Playlist URL", "source-editor-add", "source-editor-cancel", "M3U", "Xtream Codes"],
            reach: ["Playlist URL", "source-editor-add", "source-editor-cancel"], sweepMinimum: 3)
    }

    func testAuditEditorXtream() throws {
        let app = TVUI.launch(["-SpotterEmptyLibrary", "-SpotterInitialTab", "sources", "-SpotterOpenSourceEditor", "xtream"])
        XCTAssertTrue(TVUI.element(app, "source-editor-cancel").waitForExistence(timeout: 10), "the Xtream editor did not open")
        XCTAssertTrue(app.textFields["Server"].waitForExistence(timeout: 5), "Server field missing")
        TVAudit.check(
            self, app, screen: "editor-xtream", controls: ["Server", "Username", "Password", "source-editor-add", "source-editor-cancel"],
            reach: ["Server", "Username", "Password", "source-editor-cancel"], sweepMinimum: 4)
        XCTAssertTrue(app.secureTextFields["Password"].exists, "the Password field is not a secure field")
    }

    // MARK: Search

    func testAuditSearch() throws {
        let app = TVUI.launch(["-SpotterNoLogos", "-SpotterPhase5Demo", "search", "-SpotterInitialTab", "search"])
        XCTAssertTrue(TVUI.element(app, "search-channel.0").waitForExistence(timeout: 10), "no channel result")
        // Entry through the inline keyboard: type and observe the field and results change (never `searchField.hasFocus`).
        XCTAssertTrue(TVUI.typeIntoSearch(self, app, " zzzzqq"), "could not type into Search")
        let field = TVUI.searchField(app)
        XCTAssertTrue((field.value as? String)?.contains("zzzzqq") == true, "typed text is not in the field: \(String(describing: field.value))")
        settle(2)
        TVAudit.check(self, app, screen: "search", controls: ["Search", "Games", "Settings"], reach: [], sweepMinimum: 1)
    }

    // MARK: Settings and its pushed screens

    func testAuditSettings() throws {
        let app = TVUI.launch(["-SpotterPhase5Demo", "settings", "-SpotterInitialTab", "settings"])
        XCTAssertTrue(app.staticTexts["24 hours"].waitForExistence(timeout: 10))
        TVAudit.check(
            self, app, screen: "settings", controls: ["System", "Dark", "Light", "Decrease channel refresh interval", "Increase channel refresh interval", "Diagnostics"],
            reach: ["Dark", "Increase channel refresh interval", "Diagnostics"], sweepMinimum: 6)
    }

    /// The iCloud section (conflict demo): toggle, both conflict buttons and the footer, audited with the section on screen.
    func testAuditSyncSettings() throws {
        let app = TVUI.launch(["-SpotterSyncDemo", "conflict", "-SpotterInitialTab", "settings"])
        XCTAssertTrue(app.tabBars.buttons["Settings"].waitForExistence(timeout: 10))
        settle()
        XCTAssertNotNil(TVUI.focusLabel(app, "Sync with iCloud", groups: [(.down, 16)]), "the toggle never took focus")
        XCTAssertNotNil(TVUI.focusLabel(app, "Keep", groups: [(.down, 2), (.right, 2)]), "Keep never took focus")
        TVAudit.check(
            self, app, screen: "sync-settings", controls: ["Sync with iCloud", "Use ‘panel.example.com’", "Keep", "sync-footer"],
            reach: ["Sync with iCloud", "Keep"], sweepMinimum: 3)
    }

    func testAuditFavorites() throws {
        let app = TVUI.launch(["-SpotterPhase5Demo", "favorites", "-SpotterInitialTab", "settings"])
        XCTAssertTrue(TVUI.element(app, "favorite-row.1").waitForExistence(timeout: 10))
        let first = (TVUI.element(app, "favorite-row.0").label.components(separatedBy: ", ").first) ?? ""
        TVAudit.check(self, app, screen: "favorites", controls: ["favorite-row.0", "Move \(first) down", "Remove \(first)"], reach: ["Move \(first) down"], sweepMinimum: 4)
    }

    func testAuditLeagueOrder() throws {
        let app = TVUI.launch(["-SpotterPhase5Demo", "order", "-SpotterInitialTab", "settings"])
        XCTAssertTrue(TVUI.element(app, "league-row.1").waitForExistence(timeout: 10))
        let second = TVUI.element(app, "league-row.1").label
        TVAudit.check(self, app, screen: "league-order", controls: ["league-row.0", "Move \(second) up"], reach: ["Move \(second) up"], sweepMinimum: 3)
    }

    func testAuditHidden() throws {
        let app = TVUI.launch(["-SpotterPhase5Demo", "hidden", "-SpotterInitialTab", "settings"])
        XCTAssertTrue(TVUI.element(app, "hidden-row.1").waitForExistence(timeout: 10))
        let first = TVUI.element(app, "hidden-row.0").label
        TVAudit.check(self, app, screen: "hidden", controls: ["hidden-row.0", "Unhide \(first)"], reach: ["Unhide \(first)"], sweepMinimum: 3)
    }

    func testAuditAbout() throws {
        let app = TVUI.launch(["-SpotterPhase5Demo", "about", "-SpotterInitialTab", "settings"])
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS '7.70.0'")).firstMatch.waitForExistence(timeout: 10))
        TVAudit.check(self, app, screen: "about", controls: ["AetherEngine, LGPL"], reach: ["AetherEngine, LGPL"], sweepMinimum: 3)
    }

    /// Also audits the disclosure screen on the way (a pushed, pure-text screen), then the license reading screen itself.
    func testAuditLicense() throws {
        var app = TVUI.launch(["-SpotterPhase5Demo", "about", "-SpotterInitialTab", "settings"])
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS '7.70.0'")).firstMatch.waitForExistence(timeout: 10))
        XCTAssertNotNil(TVUI.focus(in: app, groups: [(.down, 30)]) { $0.label.hasPrefix("AetherEngine, LGPL") }, "the AetherEngine disclosure row never took focus")
        TVUI.press(.select)
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'LGPL-3.0'")).firstMatch.waitForExistence(timeout: 5), "the disclosure did not open")
        TVAudit.check(self, app, screen: "disclosure", controls: ["LGPL-3.0"], reach: [], sweepMinimum: 2)
        app.terminate()
        app = TVUI.launch(["-SpotterPhase5Demo", "license", "-SpotterInitialTab", "settings"])
        XCTAssertTrue(TVUI.element(app, "license-paragraph.0").waitForExistence(timeout: 10), "the license did not load")
        XCTAssertNotNil(TVUI.focus(in: app, groups: [(.down, 3)]) { $0.identifier.hasPrefix("license-") }, "no license paragraph took focus")
        TVAudit.check(self, app, screen: "license", controls: ["license-paragraph.0"], reach: [], sweepMinimum: 1)
    }

    func testAuditDiagnostics() throws {
        let app = TVUI.launch(["-SpotterPhase5Demo", "settings", "-SpotterInitialTab", "settings"])
        XCTAssertTrue(app.staticTexts["24 hours"].waitForExistence(timeout: 10))
        XCTAssertNotNil(TVUI.focus(in: app, groups: [(.down, 14)]) { $0.label == "Diagnostics" }, "the Diagnostics row never took focus")
        TVUI.press(.select)
        XCTAssertTrue(TVUI.element(app, "diagnostics-verbose-toggle").waitForExistence(timeout: 5), "Diagnostics did not open")
        TVAudit.check(self, app, screen: "diagnostics", controls: ["diagnostics-verbose-toggle"], reach: ["diagnostics-verbose-toggle"], sweepMinimum: 1)
    }
}
