import UIKit

/// Supplies the supported orientations from the player's orientation lock: the Rotate button narrows them to landscape
/// on iPhone; on iPad the lock keeps `.all`, matching the target's four iPad orientations.
final class SpotterAppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?
    ) -> UIInterfaceOrientationMask {
        MainActor.assumeIsolated { PlayerOrientationLock.shared.supportedMask }
    }
}
