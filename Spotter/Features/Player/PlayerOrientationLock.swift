import Observation
import UIKit

/// Holds the app's supported-orientation mask for the single player's Rotate button. The app delegate returns
/// `supportedMask`; a Rotate-in narrows it to landscape and asks the system to turn. What the button shows and does
/// follows the scene's actual interface orientation (`refresh()`), never the request, so a landscape-opened player
/// reads "Landscape" and a refused request cannot strand the mask.
@Observable
@MainActor
final class PlayerOrientationLock {
    static let shared = PlayerOrientationLock(requester: UIKitOrientationRequester())

    private(set) var supportedMask: UIInterfaceOrientationMask
    /// The scene's actual orientation, as of the last `refresh()`.
    private(set) var isLandscape = false
    /// The player whose Rotate narrowed the mask; only its end (or a denial of its request) restores.
    @ObservationIgnored private var overrideOwner: UUID?
    /// Identifies the newest request, so a late denial of an older one is ignored.
    @ObservationIgnored private var requestToken = 0
    @ObservationIgnored private let requester: any OrientationRequesting

    init(requester: any OrientationRequesting) {
        self.requester = requester
        supportedMask = requester.isPhone ? .allButUpsideDown : .all
        isLandscape = requester.interfaceOrientation?.isLandscape ?? false
    }

    var offersRotate: Bool { requester.isPhone }

    /// Re-reads the scene; call when the player appears and whenever its geometry changes.
    func refresh() {
        let landscape = requester.interfaceOrientation?.isLandscape ?? false
        if landscape != isLandscape { isLandscape = landscape }
    }

    /// `currentPlayerID` is the coordinator's presented controller; a button of any other (stale) controller does nothing.
    func toggle(playerID: UUID, currentPlayerID: UUID?) {
        guard offersRotate, playerID == currentPlayerID else { return }
        refresh()
        requestToken += 1
        if isLandscape {
            overrideOwner = nil
            supportedMask = baseMask
            requester.apply(supported: baseMask, requesting: .portrait, onDenied: {})
        } else {
            let token = requestToken
            overrideOwner = playerID
            supportedMask = .landscape
            requester.apply(supported: .landscape, requesting: .landscapeRight) { [weak self] in
                self?.requestDenied(token: token, owner: playerID)
            }
        }
    }

    /// The player view for `id` went away (Close, `closeSingle(id:)`, any dismissal).
    func playerEnded(id: UUID) {
        guard overrideOwner == id else { return }
        requestToken += 1
        overrideOwner = nil
        supportedMask = baseMask
        requester.apply(supported: baseMask, requesting: .portrait, onDenied: {})
    }

    private var baseMask: UIInterfaceOrientationMask { requester.isPhone ? .allButUpsideDown : .all }

    private func requestDenied(token: Int, owner: UUID) {
        guard requestToken == token, overrideOwner == owner else { return }
        overrideOwner = nil
        supportedMask = baseMask
        requester.apply(supported: baseMask, requesting: nil, onDenied: {})
    }
}
