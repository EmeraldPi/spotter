import SwiftUI
import UIKit

/// Placed inside a sheet: reports once, when focus first lands on anything in that sheet.
struct TVFocusEntryReporter: UIViewRepresentable {
    let onEnter: () -> Void

    func makeUIView(context: Context) -> TVFocusEntryView { TVFocusEntryView() }

    func updateUIView(_ view: TVFocusEntryView, context: Context) {
        view.onEnter = onEnter
    }
}

final class TVFocusEntryView: UIView {
    var onEnter: () -> Void = {}
    private var hasReported = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        NotificationCenter.default.addObserver(
            self, selector: #selector(focusChanged), name: UIFocusSystem.didUpdateNotification, object: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    @objc private func focusChanged() {
        guard !hasReported, window != nil,
            let item = UIFocusSystem.focusSystem(for: self)?.focusedItem, presentationContains(item)
        else { return }
        hasReported = true
        onEnter()
    }

    /// Whether `item` belongs to the outermost view controller this view sits in (the presented sheet).
    func presentationContains(_ item: any UIFocusEnvironment) -> Bool {
        guard let root = outermostController else { return false }
        var environment: (any UIFocusEnvironment)? = item
        while let current = environment {
            if current === root || current === root.view { return true }
            environment = current.parentFocusEnvironment
        }
        return false
    }

    private var outermostController: UIViewController? {
        var responder: UIResponder? = next
        while let current = responder, !(current is UIViewController) { responder = current.next }
        var controller = responder as? UIViewController
        while let parent = controller?.parent { controller = parent }
        return controller
    }
}
