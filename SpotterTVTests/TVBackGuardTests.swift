import SwiftUI
import Testing
import UIKit
@testable import SpotterTV

@MainActor @Suite struct TVBackGuardTests {
    private func backRecognizers(_ window: UIWindow) -> [UIGestureRecognizer] {
        (window.gestureRecognizers ?? []).filter { $0.name == TVBackGuardView.recognizerName }
    }

    @Test func theWindowCatchesOnlyBackAndOnlyWhileArmed() throws {
        let window = UIWindow()
        let view = TVBackGuardView()
        window.addSubview(view)
        let recognizer = try #require(backRecognizers(window).first)
        #expect(recognizer.allowedPressTypes == [NSNumber(value: UIPress.PressType.menu.rawValue)])
        #expect(!recognizer.isEnabled)
        view.isArmed = true
        #expect(recognizer.isEnabled)
        view.isArmed = false
        #expect(!recognizer.isEnabled)
    }

    @Test func leavingTheWindowRemovesTheRecognizer() {
        let window = UIWindow()
        let view = TVBackGuardView()
        window.addSubview(view)
        #expect(backRecognizers(window).count == 1)
        view.removeFromSuperview()
        #expect(backRecognizers(window).isEmpty)
    }

    @Test func aCaughtBackRunsTheActionOnlyWhileArmed() {
        let view = TVBackGuardView()
        var count = 0
        view.onBack = { count += 1 }
        view.backPressed()
        #expect(count == 0)
        view.isArmed = true
        view.backPressed()
        #expect(count == 1)
    }

    @Test func focusCountsOnlyInsideTheEditorsOwnController() {
        let editor = UIViewController()
        let child = UIViewController()
        editor.addChild(child)
        editor.view.addSubview(child.view)
        child.didMove(toParent: editor)
        let inside = UIButton()
        child.view.addSubview(inside)
        let probe = TVFocusEntryView()
        child.view.addSubview(probe)

        let other = UIViewController()
        let outside = UIButton()
        other.view.addSubview(outside)

        #expect(probe.presentationContains(inside))
        #expect(!probe.presentationContains(outside))
    }
}
