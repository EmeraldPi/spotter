import Foundation
import Testing
import UIKit
@testable import Spotter

@MainActor
private final class FakeOrientationRequester: OrientationRequesting {
    struct Request: Equatable {
        let supported: UIInterfaceOrientationMask
        let requested: UIInterfaceOrientationMask
    }
    var isPad = false
    private(set) var requests: [Request] = []

    func apply(supported: UIInterfaceOrientationMask, requesting: UIInterfaceOrientationMask) {
        requests.append(Request(supported: supported, requested: requesting))
    }
}

@MainActor
@Suite struct PlayerOrientationPolicyTests {
    private let idA = UUID()
    private let idB = UUID()

    @Test func startsUnlockedInPortraitFamily() {
        let lock = PlayerOrientationLock(requester: FakeOrientationRequester())
        #expect(lock.supportedMask == .allButUpsideDown)
        #expect(!lock.isLandscape)
    }

    @Test func toggleInRequestsLandscapeAndNarrowsTheMask() {
        let requester = FakeOrientationRequester()
        let lock = PlayerOrientationLock(requester: requester)
        lock.toggle(playerID: idA)
        #expect(lock.isLandscape)
        #expect(lock.supportedMask == .landscape)
        #expect(requester.requests == [.init(supported: .landscape, requested: .landscapeRight)])
    }

    @Test func toggleOutRestoresTheMaskAndRequestsPortrait() {
        let requester = FakeOrientationRequester()
        let lock = PlayerOrientationLock(requester: requester)
        lock.toggle(playerID: idA)
        lock.toggle(playerID: idA)
        #expect(!lock.isLandscape)
        #expect(lock.supportedMask == .allButUpsideDown)
        #expect(requester.requests.last == .init(supported: .allButUpsideDown, requested: .portrait))
        #expect(requester.requests.count == 2)
    }

    @Test func closingWhileLandscapeRestores() {
        let requester = FakeOrientationRequester()
        let lock = PlayerOrientationLock(requester: requester)
        lock.toggle(playerID: idA)
        lock.playerEnded(id: idA)
        #expect(!lock.isLandscape)
        #expect(lock.supportedMask == .allButUpsideDown)
        #expect(requester.requests.last == .init(supported: .allButUpsideDown, requested: .portrait))
    }

    @Test func closingWhilePortraitRequestsNothing() {
        let requester = FakeOrientationRequester()
        let lock = PlayerOrientationLock(requester: requester)
        lock.playerEnded(id: idA)
        #expect(requester.requests.isEmpty)
    }

    @Test func staleCloseOfAnotherPlayerIsANoOp() {
        let requester = FakeOrientationRequester()
        let lock = PlayerOrientationLock(requester: requester)
        lock.toggle(playerID: idB)
        lock.playerEnded(id: idA)  // A's late disappearance must not undo B's rotation
        #expect(lock.isLandscape)
        #expect(lock.supportedMask == .landscape)
        #expect(requester.requests.count == 1)
    }

    @Test func iPadOffersNoRotateAndNeverRequests() {
        let requester = FakeOrientationRequester()
        requester.isPad = true
        let lock = PlayerOrientationLock(requester: requester)
        #expect(!lock.offersRotate)
        lock.toggle(playerID: idA)
        #expect(!lock.isLandscape)
        #expect(requester.requests.isEmpty)
    }

    @Test func iPhoneOffersRotate() {
        #expect(PlayerOrientationLock(requester: FakeOrientationRequester()).offersRotate)
    }
}
