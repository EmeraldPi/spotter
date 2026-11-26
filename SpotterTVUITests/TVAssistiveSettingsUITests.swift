import UIKit
import XCTest

/// Phase 7E Task 15 (D4/Q5): GATED. Each method runs ONE assistive setting, in its own `xcodebuild`, with the setting switched on
/// by `scripts/test-tv-assistive.sh` around the run (a UI test cannot reach the simulator's preferences) and restored by that
/// script even when the run fails. The test's own job is to prove the setting is EFFECTIVE (the OS reports it to a process)
/// before it exercises the screens, and to say so in the failure when it is not - a defaults write alone proves nothing.
///
/// Skipped (never counted green) unless `SPOTTER_AT_SETTING` names the method's setting; excluded from the default run by
/// `scripts/test-tv.sh` (which checks all three methods exist).
@MainActor final class TVAssistiveSettingsUITests: XCTestCase {
    override func setUp() async throws {
        continueAfterFailure = false
    }

    private func gate(_ name: String) throws {
        let selected = ProcessInfo.processInfo.environment["SPOTTER_AT_SETTING"]
        try XCTSkipUnless(selected == name, "gated: set SPOTTER_AT_SETTING=\(name) (use scripts/test-tv-assistive.sh)")
    }

    private func settle(_ seconds: TimeInterval = 1) { RunLoop.current.run(until: Date().addingTimeInterval(seconds)) }

    /// OS-level observation of the setting from this (runner) process, attached for the record.
    private func observed() -> String {
        "voiceOver=\(UIAccessibility.isVoiceOverRunning) reduceMotion=\(UIAccessibility.isReduceMotionEnabled) "
            + "differentiateWithoutColor=\(UIAccessibility.shouldDifferentiateWithoutColor) boldText=\(UIAccessibility.isBoldTextEnabled)"
    }

    private func attachObserved(_ label: String) {
        let attachment = XCTAttachment(string: "\(label): \(observed())")
        attachment.name = "at-observed-\(label)"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    // MARK: Shared screen exercises (each is a real action with its own assertion)

    /// 7C tiles: the production readout (label + value) carries the audible state; focus moves; a click moves the audible tile.
    private func exerciseMultiview() {
        let app = TVUI.launch(["-SpotterInitialTab", "multiview", "-SpotterMultiviewDemo", "four"])
        XCTAssertTrue(TVUI.tile(app, 3).waitForExistence(timeout: 10), "four tiles never appeared")
        XCTAssertNotNil(TVUI.focusTile(app, index: 0), "tile 0 never took focus; \(TVUI.lastTrail)")
        XCTAssertEqual(TVUI.tile(app, 0).value as? String, "Audio selected")
        XCTAssertEqual(TVUI.tile(app, 1).value as? String, "Muted")
        TVUI.press(.right)
        XCTAssertTrue(TVUI.tile(app, 1).hasFocus, "Right did not move focus to tile 1")
        TVUI.press(.select)
        let deadline = Date().addingTimeInterval(3)
        while (TVUI.tile(app, 1).value as? String) != "Audio selected" && Date() < deadline { settle(0.2) }
        XCTAssertEqual(TVUI.tile(app, 1).value as? String, "Audio selected", "a click did not move the audible tile")
        XCTAssertEqual(TVUI.tile(app, 0).value as? String, "Muted")
        TVUI.attach(self, "at-multiview-click")
        app.terminate()
    }

    /// 7D Sources editor: Add Source opens the editor, the URL field takes focus, the keyboard types, Add enables.
    private func exerciseSourcesEditor() {
        let app = TVUI.launch(["-SpotterEmptyLibrary", "-SpotterInitialTab", "sources"])
        XCTAssertTrue(app.staticTexts["No sources yet"].waitForExistence(timeout: 10))
        XCTAssertTrue(TVUI.typePlaylistURL(app, "http://example.invalid/list.m3u"), "typing in the editor failed")
        XCTAssertNotNil(TVUI.focusElement(app, identifier: "source-editor-add", groups: [(.down, 8), (.up, 8)]), "Add unreachable")
        XCTAssertTrue(TVUI.element(app, "source-editor-add").isEnabled)
        TVUI.attach(self, "at-editor-typed")
        XCTAssertNotNil(TVUI.focusElement(app, identifier: "source-editor-cancel", groups: [(.down, 8), (.up, 8)]), "Cancel unreachable")
        TVUI.press(.select)
        XCTAssertTrue(app.staticTexts["No sources yet"].waitForExistence(timeout: 5), "Cancel did not close the editor")
        app.terminate()
    }

    /// 7D Search: type through the inline keyboard and observe the field and the results.
    private func exerciseSearch() {
        let app = TVUI.launch(["-SpotterNoLogos", "-SpotterPhase5Demo", "search", "-SpotterInitialTab", "search"])
        XCTAssertTrue(TVUI.element(app, "search-channel.0").waitForExistence(timeout: 10), "no channel result")
        XCTAssertTrue(TVUI.typeIntoSearch(self, app, " zzzzqq"), "could not type into Search")
        XCTAssertTrue((TVUI.searchField(app).value as? String)?.contains("zzzzqq") == true, "typed text is not in the field")
        TVUI.attach(self, "at-search-typed")
        app.terminate()
    }

    /// 7D Settings rows: a Move Down on favorites swaps the first two rows; Unhide removes a hidden-league row.
    private func exerciseSettingsRows() {
        var app = TVUI.launch(["-SpotterPhase5Demo", "favorites", "-SpotterInitialTab", "settings"])
        XCTAssertTrue(TVUI.element(app, "favorite-row.1").waitForExistence(timeout: 10))
        let first = TVUI.element(app, "favorite-row.0").label.components(separatedBy: ", ").first ?? ""
        let second = TVUI.element(app, "favorite-row.1").label.components(separatedBy: ", ").first ?? ""
        XCTAssertNotNil(TVUI.focusLabel(app, "Move \(first) down", groups: [(.down, 4), (.right, 3), (.left, 3), (.up, 4)]), "Move Down never took focus")
        TVUI.press(.select)
        let deadline = Date().addingTimeInterval(3)
        while (TVUI.element(app, "favorite-row.0").label.components(separatedBy: ", ").first ?? "") != second && Date() < deadline { settle(0.2) }
        XCTAssertEqual(TVUI.element(app, "favorite-row.0").label.components(separatedBy: ", ").first, second, "Move Down did not reorder")
        TVUI.attach(self, "at-favorites-moved")
        app.terminate()
        app = TVUI.launch(["-SpotterPhase5Demo", "hidden", "-SpotterInitialTab", "settings"])
        XCTAssertTrue(TVUI.element(app, "hidden-row.1").waitForExistence(timeout: 10))
        let hidden = TVUI.element(app, "hidden-row.0").label
        XCTAssertNotNil(TVUI.focusLabel(app, "Unhide \(hidden)", groups: [(.down, 4), (.right, 3), (.left, 3), (.up, 4)]), "Unhide never took focus")
        TVUI.press(.select)
        let gone = Date().addingTimeInterval(3)
        while TVUI.elements(app, identifierPrefix: "hidden-row.").count != 1 && Date() < gone { settle(0.2) }
        XCTAssertEqual(TVUI.elements(app, identifierPrefix: "hidden-row.").count, 1, "Unhide did not remove the row")
        TVUI.attach(self, "at-hidden-unhid")
        app.terminate()
    }

    /// 7D license reading: Down reaches the end of the license with the remote.
    private func exerciseLicenseReading() {
        let app = TVUI.launch(["-SpotterPhase5Demo", "license", "-SpotterInitialTab", "settings"])
        XCTAssertTrue(TVUI.element(app, "license-paragraph.0").waitForExistence(timeout: 10))
        let last = TVUI.element(app, "license-last-paragraph")
        var presses = 0
        while presses < 200 && !(last.exists && last.hasFocus) { TVUI.press(.down); presses += 1 }
        XCTAssertTrue(last.exists && last.hasFocus, "the last paragraph never took focus in \(presses) presses")
        TVUI.attach(self, "at-license-end")
        app.terminate()
    }

    /// Games Day buttons: focus never selects, a click does (the DWC checkmark is visible on the selected one).
    private func exerciseDayButtons() {
        let app = TVUI.launch(["-SpotterInitialTab", "games"])
        XCTAssertTrue(app.buttons["Tomorrow"].waitForExistence(timeout: 10))
        var entered = false
        let tomorrow = TVUI.navigate(in: app, maxSteps: 6) { element in
            switch element.label {
            case "Tomorrow": return nil
            case "Today": return .right
            default:
                if !entered { entered = true; return .down }
                return .up
            }
        }
        XCTAssertNotNil(tomorrow, "Tomorrow never took focus")
        XCTAssertTrue(app.buttons["Today"].isSelected)
        TVUI.press(.select)
        let deadline = Date().addingTimeInterval(3)
        while !app.buttons["Tomorrow"].isSelected && Date() < deadline { settle(0.2) }
        XCTAssertTrue(app.buttons["Tomorrow"].isSelected, "the click did not select Tomorrow")
        TVUI.attach(self, "at-day-selected")
        app.terminate()
    }

    // MARK: The restoration observer

    /// Run by `scripts/test-tv-assistive.sh` before and after each setting run with `SPOTTER_AT_SETTING=observe` and
    /// `SPOTTER_AT_EXPECT="voiceover=<0|1> reduce-motion=<0|1> differentiate-without-color=<0|1>"` (the snapshot of the initial
    /// state): the OS-level state seen by a process must equal the snapshot, so a restore is observed, not only read back.
    func testObservedStateMatchesTheSnapshot() throws {
        try gate("observe")
        let expected = ProcessInfo.processInfo.environment["SPOTTER_AT_EXPECT"] ?? ""
        let actual = "voiceover=\(UIAccessibility.isVoiceOverRunning ? 1 : 0) reduce-motion=\(UIAccessibility.isReduceMotionEnabled ? 1 : 0) "
            + "differentiate-without-color=\(UIAccessibility.shouldDifferentiateWithoutColor ? 1 : 0)"
        attachObserved("observe")
        let note = XCTAttachment(string: "expected: \(expected)\nactual:   \(actual)")
        note.name = "at-observe-compare"
        note.lifetime = .keepAlways
        add(note)
        XCTAssertFalse(expected.isEmpty, "SPOTTER_AT_EXPECT is missing")
        XCTAssertEqual(actual, expected, "the effective accessibility state differs from the snapshot")
    }

    // MARK: The three gated settings

    func testVoiceOver() throws {
        try gate("voiceover")
        attachObserved("voiceover-start")
        XCTAssertTrue(UIAccessibility.isVoiceOverRunning, "VoiceOver is not effective in this process (the setting was not consumed): see at-observed-voiceover-start")
        // App-side effect (the only one): the player keeps its controls past the 4 s fade (V-VO).
        let app = TVUI.launch(["-SpotterPlaybackDemo", "single"])
        XCTAssertTrue(TVUI.element(app, "tv-player").waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["Close player"].waitForExistence(timeout: 5))
        settle(7)
        XCTAssertTrue(app.buttons["Close player"].exists, "VoiceOver on: the player controls faded")
        TVUI.attach(self, "at-voiceover-player-controls-after-7s")
        app.terminate()
        // If the remote no longer moves focus with VoiceOver on, say so rather than pass.
        let probe = TVUI.launch(["-SpotterInitialTab", "multiview", "-SpotterMultiviewDemo", "four"])
        XCTAssertTrue(TVUI.tile(probe, 3).waitForExistence(timeout: 10))
        XCTAssertNotNil(TVUI.focusTile(probe, index: 0), "VoiceOver on: remote presses did not reach a tile (automation unavailable); \(TVUI.lastTrail)")
        probe.terminate()
        exerciseMultiview()
        exerciseSourcesEditor()
        exerciseSearch()
        exerciseSettingsRows()
        exerciseLicenseReading()
        attachObserved("voiceover-end")
    }

    func testReduceMotion() throws {
        try gate("reduce-motion")
        attachObserved("reduce-motion-start")
        XCTAssertTrue(UIAccessibility.isReduceMotionEnabled, "Reduce Motion is not effective in this process (the setting was not consumed): see at-observed-reduce-motion-start")
        exerciseMultiview()
        exerciseSourcesEditor()
        exerciseSearch()
        exerciseSettingsRows()
        exerciseLicenseReading()
        exerciseDayButtons()
        attachObserved("reduce-motion-end")
    }

    func testDifferentiateWithoutColor() throws {
        try gate("differentiate-without-color")
        attachObserved("dwc-start")
        XCTAssertTrue(UIAccessibility.shouldDifferentiateWithoutColor, "Differentiate Without Color is not effective in this process (the setting was not consumed): see at-observed-dwc-start")
        exerciseDayButtons()
        exerciseMultiview()
        exerciseSourcesEditor()
        exerciseSearch()
        exerciseSettingsRows()
        attachObserved("dwc-end")
    }
}
