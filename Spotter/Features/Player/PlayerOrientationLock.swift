import Observation
import SwiftUI
import UIKit

/// Holds the app's supported-orientation mask for the single player's Rotate button. The app delegate returns
/// `supportedMask`; rotating in narrows it to landscape and asks the system to turn, rotating out (or the player
/// going away) restores the normal mask and asks for portrait. An app-requested geometry change is honored even when
/// the user's portrait lock is on.
@Observable
@MainActor
final class PlayerOrientationLock {
    static let shared = PlayerOrientationLock(requester: UIKitOrientationRequester())

    private(set) var supportedMask: UIInterfaceOrientationMask = .allButUpsideDown
    private(set) var isLandscape = false
    /// The player that rotated; only its end restores, so a stale player's late disappearance is a no-op.
    @ObservationIgnored private var rotatedPlayerID: UUID?
    @ObservationIgnored private let requester: any OrientationRequesting

    init(requester: any OrientationRequesting) {
        self.requester = requester
    }

    var offersRotate: Bool { !requester.isPad }

    func toggle(playerID: UUID) {
        guard offersRotate else { return }
        if isLandscape {
            restore()
        } else {
            isLandscape = true
            rotatedPlayerID = playerID
            supportedMask = .landscape
            requester.apply(supported: .landscape, requesting: .landscapeRight)
        }
    }

    /// The player view for `id` went away (Close, `closeSingle(id:)`, any dismissal).
    func playerEnded(id: UUID) {
        guard isLandscape, rotatedPlayerID == id else { return }
        restore()
    }

    private func restore() {
        isLandscape = false
        rotatedPlayerID = nil
        supportedMask = .allButUpsideDown
        requester.apply(supported: .allButUpsideDown, requesting: .portrait)
    }
}
