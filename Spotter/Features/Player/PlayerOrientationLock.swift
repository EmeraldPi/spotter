import Observation
import UIKit

/// Holds the supported-orientation mask, per scene, for the single player's Rotate button. The app delegate returns
/// `supportedMask(for:)` for the window it is asked about; a Rotate-in narrows only the player's own scene to landscape
/// and asks that scene to turn. What the button shows and does follows the scene's actual interface orientation
/// (`refresh(scene:)`), never the request, so a landscape-opened player reads "Landscape" and a refused request cannot
/// strand the mask.
@Observable
@MainActor
final class PlayerOrientationLock {
    static let shared = PlayerOrientationLock(requester: UIKitOrientationRequester())

    private struct SceneState {
        /// The player whose Rotate narrowed the mask. It is the obligation to bring the scene back to portrait: it
        /// outlives a Rotate-out until portrait is actually observed, or the player ends.
        var owner: UUID?
        var forcesLandscape = false
        var isLandscape = false
    }

    private var scenes: [String: SceneState] = [:]
    /// Identifies the newest request, so a late denial of an older one is ignored.
    @ObservationIgnored private var requestToken = 0
    @ObservationIgnored private let requester: any OrientationRequesting

    init(requester: any OrientationRequesting) {
        self.requester = requester
    }

    var offersRotate: Bool { requester.isPhone }

    func supportedMask(for scene: String?) -> UIInterfaceOrientationMask {
        if let scene, scenes[scene]?.forcesLandscape == true { return .landscape }
        return baseMask
    }

    func isLandscape(in scene: String?) -> Bool {
        scene.flatMap { scenes[$0]?.isLandscape } ?? false
    }

    /// Re-reads the scene; call when the player appears and whenever its geometry changes. Observing portrait also
    /// discharges a pending portrait obligation.
    func refresh(scene: String?) {
        guard let scene else { return }
        let landscape = requester.interfaceOrientation(in: scene)?.isLandscape ?? false
        var state = scenes[scene] ?? SceneState()
        let wasLandscape = state.isLandscape
        state.isLandscape = landscape
        if !landscape, !state.forcesLandscape { state.owner = nil }
        if wasLandscape != landscape || scenes[scene]?.owner != state.owner { scenes[scene] = state }
    }

    /// `currentPlayerID` is the coordinator's presented controller; a button of any other (stale) controller does nothing.
    func toggle(playerID: UUID, currentPlayerID: UUID?, scene: String?) {
        guard offersRotate, playerID == currentPlayerID, let scene else { return }
        refresh(scene: scene)
        var state = scenes[scene] ?? SceneState()
        requestToken += 1
        if state.isLandscape {
            // Restore the mask now, but keep the owner: the scene is not portrait until we see it.
            state.forcesLandscape = false
            scenes[scene] = state
            requester.apply(in: scene, supported: baseMask, requesting: .portrait, onDenied: {})
        } else {
            let token = requestToken
            state.owner = playerID
            state.forcesLandscape = true
            scenes[scene] = state
            requester.apply(in: scene, supported: .landscape, requesting: .landscapeRight) { [weak self] in
                self?.requestDenied(token: token, owner: playerID, scene: scene)
            }
        }
    }

    /// The player view for `id` went away (Close, `closeSingle(id:)`, any dismissal).
    func playerEnded(id: UUID) {
        guard let (scene, state) = scenes.first(where: { $0.value.owner == id }) else { return }
        requestToken += 1
        var cleared = state
        cleared.owner = nil
        cleared.forcesLandscape = false
        scenes[scene] = cleared
        requester.apply(in: scene, supported: baseMask, requesting: .portrait, onDenied: {})
    }

    private var baseMask: UIInterfaceOrientationMask { requester.isPhone ? .allButUpsideDown : .all }

    private func requestDenied(token: Int, owner: UUID, scene: String) {
        guard requestToken == token, var state = scenes[scene], state.owner == owner, state.forcesLandscape else { return }
        state.owner = nil
        state.forcesLandscape = false
        scenes[scene] = state
        requester.apply(in: scene, supported: baseMask, requesting: nil, onDenied: {})
    }
}
