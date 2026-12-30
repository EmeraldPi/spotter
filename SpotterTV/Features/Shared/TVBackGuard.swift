import SwiftUI
import UIKit

/// Catches the remote's Back button on the window itself while `isArmed`. A sheet has no focus until its opening animation
/// ends, and `onExitCommand` only works with focus, so a Back press in that gap would leave the app.
struct TVBackGuard: UIViewRepresentable {
    let isArmed: Bool
    let onBack: () -> Void

    func makeUIView(context: Context) -> TVBackGuardView { TVBackGuardView() }

    func updateUIView(_ view: TVBackGuardView, context: Context) {
        view.onBack = onBack
        view.isArmed = isArmed
    }
}

final class TVBackGuardView: UIView {
    static let recognizerName = "spotter.back-guard"

    var onBack: () -> Void = {}
    var isArmed = false {
        didSet { recognizer.isEnabled = isArmed }
    }

    private let recognizer = UITapGestureRecognizer()

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        recognizer.name = Self.recognizerName
        recognizer.allowedPressTypes = [NSNumber(value: UIPress.PressType.menu.rawValue)]
        recognizer.isEnabled = false
        recognizer.addTarget(self, action: #selector(backPressed))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func willMove(toWindow newWindow: UIWindow?) {
        super.willMove(toWindow: newWindow)
        recognizer.view?.removeGestureRecognizer(recognizer)
        newWindow?.addGestureRecognizer(recognizer)
    }

    @objc func backPressed() {
        if isArmed { onBack() }
    }
}
