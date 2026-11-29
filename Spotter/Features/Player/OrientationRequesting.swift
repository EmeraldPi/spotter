import UIKit

/// The seam between the orientation policy and UIKit, so the policy is testable without window scenes. A scene is named
/// by its session's persistent identifier: the app supports several scenes, and the player's own scene is the only one
/// ever read or changed.
@MainActor
protocol OrientationRequesting {
    /// iPad (Stage Manager, split view) ignores orientation requests and keeps all four orientations.
    var isPhone: Bool { get }
    /// What `scene` is actually showing; nil when it is gone.
    func interfaceOrientation(in scene: String) -> UIInterfaceOrientation?
    /// Publishes the supported mask for `scene`, then (when `requesting` is non-nil) asks that scene to move there.
    /// `onDenied` runs if UIKit refuses the geometry request.
    func apply(
        in scene: String, supported: UIInterfaceOrientationMask, requesting: UIInterfaceOrientationMask?,
        onDenied: @escaping @MainActor () -> Void)
}

/// Public API only: invalidate the supported orientations on the scene's view controllers, then request a geometry update.
@MainActor
struct UIKitOrientationRequester: OrientationRequesting {
    var isPhone: Bool { UIDevice.current.isPhone }

    func interfaceOrientation(in scene: String) -> UIInterfaceOrientation? {
        windowScene(scene)?.effectiveGeometry.interfaceOrientation
    }

    func apply(
        in sceneID: String, supported: UIInterfaceOrientationMask, requesting: UIInterfaceOrientationMask?,
        onDenied: @escaping @MainActor () -> Void
    ) {
        guard let scene = windowScene(sceneID) else {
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

    private func windowScene(_ id: String) -> UIWindowScene? {
        UIApplication.shared.connectedScenes.lazy
            .compactMap { $0 as? UIWindowScene }
            .first { $0.session.persistentIdentifier == id }
    }
}
