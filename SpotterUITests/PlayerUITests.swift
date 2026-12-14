import XCTest

/// The iOS single player on the agent iPhone: presentation, both track pickers, the info sheet, chrome fade
/// and the stays-local AirPlay notice. Every wait is bounded. The chrome fades after 4 s
/// (`AutoHidingVisibility` default); tests act fast or re-reveal, and waits straddle the fade with margin.
///
/// Label drift vs the 2026-11-28 evidence record (verified against the running app): the move button reads
/// "Show on AirPlay" (receiver-neutral copy, fix round 2), and only the `airplay-movable` scenario shows it —
/// `airplay-local` is sound-only with no button, so test 6 runs on `airplay-movable`.
@MainActor final class PlayerUITests: XCTestCase {
    override func setUp() async throws { continueAfterFailure = false }

    private func waitForVanished(_ element: XCUIElement, timeout: TimeInterval, _ message: String) {
        // The chrome is gone when Close player is out of the AX tree OR not hittable: XCUI `exists` keeps
        // matching the faded button (the idb tree proves it leaves the hierarchy), but `allowsHitTesting(false)`
        // always clears `isHittable`, so hittability is the observable fade signal.
        let deadline = Date().addingTimeInterval(timeout)
        while element.exists && element.isHittable && Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.25))
        }
        XCTAssertFalse(element.isHittable, message)
    }

    private func wait(_ seconds: TimeInterval) { RunLoop.current.run(until: Date().addingTimeInterval(seconds)) }

    func testPlayerAppearsWithControls() throws {
        let app = SpotterUI.launch(["-SpotterPlaybackDemo", "single"])
        XCTAssertTrue(app.buttons["Close player"].waitForExistence(timeout: 10), "the player did not appear")
        SpotterUI.attach(self, "testPlayerAppearsWithControls-player")
    }

    func testSubtitlesPickerChangesValue() throws {
        let app = SpotterUI.launch(["-SpotterPlaybackDemo", "tracks"])
        SpotterUI.openPicker(self, app, control: "Subtitles", picker: "Subtitles")
        let french = app.buttons["French"]
        XCTAssertTrue(french.waitForExistence(timeout: 5), "the French subtitle row never appeared")
        french.tap()
        SpotterUI.waitForValue(
            app.buttons["Subtitles"], "French", timeout: 5, "the Subtitles button did not take the French pick")
        SpotterUI.attach(self, "testSubtitlesPickerChangesValue-french")
    }

    func testAudioPickerChangesValue() throws {
        let app = SpotterUI.launch(["-SpotterPlaybackDemo", "tracks"])
        SpotterUI.openPicker(self, app, control: "Audio tracks", picker: "Audio")
        let stereo = app.buttons["Stereo · ac3"]
        XCTAssertTrue(stereo.waitForExistence(timeout: 5), "the Stereo audio row never appeared")
        stereo.tap()
        SpotterUI.waitForValue(
            app.buttons["Audio tracks"], "Stereo · ac3", timeout: 5,
            "the Audio tracks button did not take the Stereo pick")
        XCTAssertEqual(
            app.buttons["Subtitles"].value as? String, "Off", "picking audio must not change the subtitles value")
        SpotterUI.attach(self, "testAudioPickerChangesValue-stereo")
    }

    func testStreamInfoSheetStaysOpenPastChromeFade() throws {
        let app = SpotterUI.launch(["-SpotterPlaybackDemo", "tracks"])
        SpotterUI.openPicker(self, app, control: "Stream information", picker: "Stream information")
        let channel = app.descendants(matching: .any)["Channel"]
        XCTAssertTrue(channel.waitForExistence(timeout: 5), "the stream information sheet did not open")
        // Hold the sheet open PAST the 4 s chrome fade: it must not live in the faded controls.
        wait(6)
        XCTAssertTrue(channel.exists, "the sheet closed itself when the controls faded")
        SpotterUI.attach(self, "testStreamInfoSheetStaysOpenPastChromeFade-sheet-after-fade")
    }

    func testChromeFadesAndTapReshows() throws {
        let app = SpotterUI.launch(["-SpotterPlaybackDemo", "single"])
        XCTAssertTrue(app.buttons["Close player"].waitForExistence(timeout: 10), "the player did not appear")
        waitForVanished(app.buttons["Close player"], timeout: 10, "the controls never faded")
        SpotterUI.video(app).tap()
        XCTAssertTrue(
            app.buttons["Close player"].waitForExistence(timeout: 3), "tapping the video did not bring the controls back")
        SpotterUI.attach(self, "testChromeFadesAndTapReshows-revealed")
    }

    func testAirPlayMovableNoticeShowsShowOnAirPlay() throws {
        // `airplay-local` is sound-only (no move button); the tall move button lives on `airplay-movable`.
        let app = SpotterUI.launch(["-SpotterPlaybackDemo", "airplay-movable"])
        XCTAssertTrue(app.buttons["Close player"].waitForExistence(timeout: 10), "the player did not appear")
        let notice = "Sound is playing through AirPlay. The picture stays on this device."
        XCTAssertTrue(
            app.staticTexts[notice].waitForExistence(timeout: 5), "the stays-local AirPlay notice never appeared")
        let show = app.buttons["Show on AirPlay"]
        XCTAssertTrue(show.waitForExistence(timeout: 5), "the Show on AirPlay button never appeared")
        XCTAssertGreaterThanOrEqual(show.frame.height, 44, "the Show on AirPlay button is shorter than 44 pt")
        SpotterUI.attach(self, "testAirPlayMovableNoticeShowsShowOnAirPlay-notice")
    }
}
