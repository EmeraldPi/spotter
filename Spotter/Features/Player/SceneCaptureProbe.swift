import SwiftUI
import UIKit

/// An invisible view that reports whether its scene is captured: once when it joins a window, then on every change.
struct SceneCaptureProbe: UIViewRepresentable {
    let onChange: (Bool) -> Void

    func makeUIView(context: Context) -> ProbeView {
        let view = ProbeView()
        view.onChange = onChange
        view.isUserInteractionEnabled = false
        view.isAccessibilityElement = false
        return view
    }

    func updateUIView(_ view: ProbeView, context: Context) { view.onChange = onChange }

    final class ProbeView: UIView {
        var onChange: ((Bool) -> Void)?

        override init(frame: CGRect) {
            super.init(frame: frame)
            registerForTraitChanges([UITraitSceneCaptureState.self]) { (view: ProbeView, _) in view.report() }
        }

        @available(*, unavailable) required init?(coder: NSCoder) { nil }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window != nil { report() }
        }

        private func report() {
            onChange?(SceneCaptureMapping.isMirrored(traitCollection.sceneCaptureState))
        }
    }
}
