import UIKit

/// The seam between the orientation policy and UIKit, so the policy is testable without a window scene.
@MainActor
protocol OrientationRequesting {
    /// iPad (Stage Manager, split view) ignores orientation requests and keeps all four orientations.
    var isPhone: Bool { get }
    /// What the presenting scene is actually showing; nil without a scene.
    var interfaceOrientation: UIInterfaceOrientation? { get }
    /// Publishes the supported mask, then (when `requesting` is non-nil) asks the system to move there.
    /// `onDenied` runs if UIKit refuses the geometry request.
    func apply(
        supported: UIInterfaceOrientationMask, requesting: UIInterfaceOrientationMask?,
        onDenied: @escaping @MainActor () -> Void)
}

/// Public API only: invalidate the supported orientations on the view controllers, then request a geometry update.
@MainActor
struct UIKitOrientationRequester: OrientationRequesting {
    var isPhone: Bool { UIDevice.current.isPhone }

    var interfaceOrientation: UIInterfaceOrientation? { scene?.effectiveGeometry.interfaceOrientation }

    private var scene: UIWindowScene? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first
    }

    func apply(
        supported: UIInterfaceOrientationMask, requesting: UIInterfaceOrientationMask?,
        onDenied: @escaping @MainActor () -> Void
    ) {
        guard let scene else {
            if requesting != nil { onDenied() }
            return
        }
        var controller = scene.keyWindow?.rootViewController
        while let current = controller {
            current.setNeedsUpdateOfSupportedInterfaceOrientations()
            controller = current.presentedViewController
        }
        guard let requesting else { return }
        scene.requestGeometryUpdate(.iOS(interfaceOrientations: requesting)) { _ in
            Task { @MainActor in onDenied() }
        }
    }
}
