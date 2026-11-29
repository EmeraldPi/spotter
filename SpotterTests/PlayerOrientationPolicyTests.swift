import Foundation
import Testing
import UIKit
@testable import Spotter

@MainActor
private final class FakeOrientationRequester: OrientationRequesting {
    struct Request: Equatable {
        let supported: UIInterfaceOrientationMask
        let requested: UIInterfaceOrientationMask?
    }
    var isPhone = true
    var interfaceOrientation: UIInterfaceOrientation? = .portrait
    private(set) var requests: [Request] = []
    private var denials: [@MainActor () -> Void] = []

    func apply(
        supported: UIInterfaceOrientationMask, requesting: UIInterfaceOrientationMask?,
        onDenied: @escaping @MainActor () -> Void
    ) {
        requests.append(Request(supported: supported, requested: requesting))
        denials.append(onDenied)
    }

    /// UIKit refusing request `index`.
    func deny(_ index: Int) { denials[index]() }
}

@MainActor
@Suite struct PlayerOrientationPolicyTests {
    private let idA = UUID()
    private let idB = UUID()

    private func make(
        phone: Bool = true, orientation: UIInterfaceOrientation = .portrait
    ) -> (PlayerOrientationLock, FakeOrientationRequester) {
        let requester = FakeOrientationRequester()
        requester.isPhone = phone
        requester.interfaceOrientation = orientation
        return (PlayerOrientationLock(requester: requester), requester)
    }

    @Test func startsUnlockedInPortraitFamily() {
        let (lock, _) = make()
        #expect(lock.supportedMask == .allButUpsideDown)
        #expect(!lock.isLandscape)
    }

    @Test func toggleInRequestsLandscapeAndNarrowsTheMask() {
        let (lock, requester) = make()
        lock.toggle(playerID: idA, currentPlayerID: idA)
        #expect(lock.supportedMask == .landscape)
        #expect(requester.requests == [.init(supported: .landscape, requested: .landscapeRight)])
    }

    @Test func uiFollowsTheInterfaceNotTheRequest() {
        let (lock, requester) = make()
        lock.toggle(playerID: idA, currentPlayerID: idA)
        #expect(!lock.isLandscape)  // not rotated yet
        requester.interfaceOrientation = .landscapeRight
        lock.refresh()
        #expect(lock.isLandscape)
    }

    @Test func landscapeOpenedPlayerReadsLandscapeAndRotatesToPortrait() {
        let (lock, requester) = make(orientation: .landscapeLeft)
        lock.refresh()
        #expect(lock.isLandscape)
        lock.toggle(playerID: idA, currentPlayerID: idA)
        #expect(requester.requests == [.init(supported: .allButUpsideDown, requested: .portrait)])
        #expect(lock.supportedMask == .allButUpsideDown)
    }

    @Test func toggleOutRestoresTheMaskAndRequestsPortrait() {
        let (lock, requester) = make()
        lock.toggle(playerID: idA, currentPlayerID: idA)
        requester.interfaceOrientation = .landscapeRight
        lock.refresh()
        lock.toggle(playerID: idA, currentPlayerID: idA)
        #expect(lock.supportedMask == .allButUpsideDown)
        #expect(requester.requests.last == .init(supported: .allButUpsideDown, requested: .portrait))
    }

    @Test func closingWhileOverridingRestores() {
        let (lock, requester) = make()
        lock.toggle(playerID: idA, currentPlayerID: idA)
        lock.playerEnded(id: idA)
        #expect(lock.supportedMask == .allButUpsideDown)
        #expect(requester.requests.last == .init(supported: .allButUpsideDown, requested: .portrait))
    }

    @Test func closingWithoutAnOverrideRequestsNothing() {
        let (lock, requester) = make(orientation: .landscapeRight)
        lock.playerEnded(id: idA)
        #expect(requester.requests.isEmpty)
    }

    @Test func staleCloseOfAnotherPlayerIsANoOp() {
        let (lock, requester) = make()
        lock.toggle(playerID: idB, currentPlayerID: idB)
        lock.playerEnded(id: idA)
        #expect(lock.supportedMask == .landscape)
        #expect(requester.requests.count == 1)
    }

    @Test func staleControllerButtonIsANoOp() {
        let (lock, requester) = make()
        lock.toggle(playerID: idA, currentPlayerID: idB)
        #expect(requester.requests.isEmpty)
        #expect(lock.supportedMask == .allButUpsideDown)
    }

    @Test func denialRollsTheMaskBackWithoutRequestingGeometry() {
        let (lock, requester) = make()
        lock.toggle(playerID: idA, currentPlayerID: idA)
        requester.deny(0)
        #expect(lock.supportedMask == .allButUpsideDown)
        #expect(requester.requests.last == .init(supported: .allButUpsideDown, requested: nil))
        // The override is gone, so A's close adds nothing.
        lock.playerEnded(id: idA)
        #expect(requester.requests.count == 2)
    }

    @Test func lateDenialNeverTouchesANewerPlayersOverride() {
        let (lock, requester) = make()
        lock.toggle(playerID: idA, currentPlayerID: idA)
        lock.playerEnded(id: idA)
        lock.toggle(playerID: idB, currentPlayerID: idB)
        let before = requester.requests.count
        requester.deny(0)  // A's request, long superseded
        #expect(lock.supportedMask == .landscape)
        #expect(requester.requests.count == before)
        requester.deny(2)  // B's own request is still honored as a denial
        #expect(lock.supportedMask == .allButUpsideDown)
    }

    @Test func iPadKeepsEveryOrientationAndOffersNoRotate() {
        let (lock, requester) = make(phone: false)
        #expect(!lock.offersRotate)
        #expect(lock.supportedMask == .all)
        lock.toggle(playerID: idA, currentPlayerID: idA)
        #expect(requester.requests.isEmpty)
        #expect(lock.supportedMask == .all)
    }

    @Test func iPhoneOffersRotate() {
        #expect(make().0.offersRotate)
    }
}

@Suite struct PlayerControlRowLayoutTests {
    @Test func sixControlsTightenToFitAPhone() {
        let widths = [CGFloat](repeating: 58, count: 6)
        let spacing = PlayerControlRowLayout.spacing(widths: widths, available: 370)
        #expect(abs(spacing - 4.4) < 0.001)
        #expect(widths.reduce(0, +) + spacing * 5 <= 370 + 0.001)
    }

    @Test func fewControlsKeepTheNormalSpacing() {
        let widths = [CGFloat](repeating: 58, count: 4)
        #expect(PlayerControlRowLayout.spacing(widths: widths, available: 370) == 16)
    }

    @Test func spacingNeverGoesNegative() {
        let widths = [CGFloat](repeating: 58, count: 7)
        #expect(PlayerControlRowLayout.spacing(widths: widths, available: 300) == 0)
    }
}
