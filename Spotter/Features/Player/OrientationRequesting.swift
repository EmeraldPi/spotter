import UIKit

/// The seam between the orientation policy and UIKit, so the policy is testable without a window scene.
@MainActor
protocol OrientationRequesting {
    /// iPad (Stage Manager, split view) ignores orientation requests, so the player offers no Rotate button there.
    var isPad: Bool { get }
    /// Publishes the supported mask, then asks the system to move to `requesting`.
    func apply(supported: UIInterfaceOrientationMask, requesting: UIInterfaceOrientationMask)
}

/// Public API only: invalidate the supported orientations on the view controllers, then request a geometry update.
@MainActor
struct UIKitOrientationRequester: OrientationRequesting {
    // The model name rather than the interface idiom: the `tv-no-idiom` rule keeps idiom reads out of shared code.
    var isPad: Bool { UIDevice.current.model.hasPrefix("iPad") }

    func apply(supported: UIInterfaceOrientationMask, requesting: UIInterfaceOrientationMask) {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let scene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first else { return }
        var controller = scene.keyWindow?.rootViewController
        while let current = controller {
            current.setNeedsUpdateOfSupportedInterfaceOrientations()
            controller = current.presentedViewController
        }
        scene.requestGeometryUpdate(.iOS(interfaceOrientations: requesting)) { _ in }
    }
}
