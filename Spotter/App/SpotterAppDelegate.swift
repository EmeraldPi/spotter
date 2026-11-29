import UIKit

/// Supplies the supported orientations from the player's orientation lock, for the scene of the window it is asked about:
/// the Rotate button narrows only the player's own scene to landscape on iPhone; iPad keeps `.all`.
final class SpotterAppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?
    ) -> UIInterfaceOrientationMask {
        let scene = window?.windowScene?.session.persistentIdentifier
        return MainActor.assumeIsolated { PlayerOrientationLock.shared.supportedMask(for: scene) }
    }
}
