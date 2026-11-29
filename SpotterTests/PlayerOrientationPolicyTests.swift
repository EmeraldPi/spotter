import Foundation
import Testing
import SwiftUI
import UIKit
@testable import Spotter

@MainActor
private final class FakeOrientationRequester: OrientationRequesting {
    struct Request: Equatable {
        let scene: String
        let supported: UIInterfaceOrientationMask
        let requested: UIInterfaceOrientationMask?
    }
    var isPhone = true
    var orientations: [String: UIInterfaceOrientation] = [:]
    private(set) var requests: [Request] = []
    private var denials: [@MainActor () -> Void] = []

    func interfaceOrientation(in scene: String) -> UIInterfaceOrientation? { orientations[scene] }

    func apply(
        in scene: String, supported: UIInterfaceOrientationMask, requesting: UIInterfaceOrientationMask?,
        onDenied: @escaping @MainActor () -> Void
    ) {
        requests.append(Request(scene: scene, supported: supported, requested: requesting))
        denials.append(onDenied)
    }

    /// UIKit refusing request `index`.
    func deny(_ index: Int) { denials[index]() }
}

@MainActor
@Suite struct PlayerOrientationPolicyTests {
    private let idA = UUID()
    private let idB = UUID()
    private let s1 = "scene-1"
    private let s2 = "scene-2"

    private func make(
        phone: Bool = true, orientation: UIInterfaceOrientation = .portrait
    ) -> (PlayerOrientationLock, FakeOrientationRequester) {
        let requester = FakeOrientationRequester()
        requester.isPhone = phone
        requester.orientations = ["scene-1": orientation, "scene-2": .portrait]
        return (PlayerOrientationLock(requester: requester), requester)
    }

    private func rotateIn(_ lock: PlayerOrientationLock, _ requester: FakeOrientationRequester, id: UUID, scene: String) {
        lock.toggle(playerID: id, currentPlayerID: id, scene: scene)
        requester.orientations[scene] = .landscapeRight
        lock.refresh(scene: scene)
    }

    @Test func startsUnlockedInPortraitFamily() {
        let (lock, _) = make()
        #expect(lock.supportedMask(for: s1) == .allButUpsideDown)
        #expect(!lock.isLandscape(in: s1))
    }

    @Test func toggleInRequestsLandscapeAndNarrowsTheMask() {
        let (lock, requester) = make()
        lock.toggle(playerID: idA, currentPlayerID: idA, scene: s1)
        #expect(lock.supportedMask(for: s1) == .landscape)
        #expect(requester.requests == [.init(scene: s1, supported: .landscape, requested: .landscapeRight)])
    }

    @Test func uiFollowsTheInterfaceNotTheRequest() {
        let (lock, requester) = make()
        lock.toggle(playerID: idA, currentPlayerID: idA, scene: s1)
        #expect(!lock.isLandscape(in: s1))
        requester.orientations[s1] = .landscapeRight
        lock.refresh(scene: s1)
        #expect(lock.isLandscape(in: s1))
    }

    @Test func landscapeOpenedPlayerReadsLandscapeAndRotatesToPortrait() {
        let (lock, requester) = make(orientation: .landscapeLeft)
        lock.refresh(scene: s1)
        #expect(lock.isLandscape(in: s1))
        lock.toggle(playerID: idA, currentPlayerID: idA, scene: s1)
        #expect(requester.requests == [.init(scene: s1, supported: .allButUpsideDown, requested: .portrait)])
    }

    @Test func toggleOutRestoresTheMaskAndRequestsPortrait() {
        let (lock, requester) = make()
        rotateIn(lock, requester, id: idA, scene: s1)
        lock.toggle(playerID: idA, currentPlayerID: idA, scene: s1)
        #expect(lock.supportedMask(for: s1) == .allButUpsideDown)
        #expect(requester.requests.last == .init(scene: s1, supported: .allButUpsideDown, requested: .portrait))
    }

    @Test func deniedRotateOutThenCloseStillRequestsPortrait() {
        let (lock, requester) = make()
        rotateIn(lock, requester, id: idA, scene: s1)
        lock.toggle(playerID: idA, currentPlayerID: idA, scene: s1)  // out; UIKit never turns the scene
        #expect(lock.supportedMask(for: s1) == .allButUpsideDown)
        let before = requester.requests.count
        lock.playerEnded(id: idA, scene: s1)  // the obligation survived
        #expect(requester.requests.count == before + 1)
        #expect(requester.requests.last == .init(scene: s1, supported: .allButUpsideDown, requested: .portrait))
    }

    @Test func observedPortraitClearsTheObligation() {
        let (lock, requester) = make()
        rotateIn(lock, requester, id: idA, scene: s1)
        lock.toggle(playerID: idA, currentPlayerID: idA, scene: s1)
        requester.orientations[s1] = .portrait
        lock.refresh(scene: s1)
        let before = requester.requests.count
        lock.playerEnded(id: idA, scene: s1)
        #expect(requester.requests.count == before)
    }

    @Test func closingWhileOverridingRestores() {
        let (lock, requester) = make()
        lock.toggle(playerID: idA, currentPlayerID: idA, scene: s1)
        lock.playerEnded(id: idA, scene: s1)
        #expect(lock.supportedMask(for: s1) == .allButUpsideDown)
        #expect(requester.requests.last == .init(scene: s1, supported: .allButUpsideDown, requested: .portrait))
    }

    @Test func closingWithoutAnOverrideRequestsNothing() {
        let (lock, requester) = make(orientation: .landscapeRight)
        lock.playerEnded(id: idA, scene: s1)
        #expect(requester.requests.isEmpty)
    }

    @Test func staleCloseOfAnotherPlayerIsANoOp() {
        let (lock, requester) = make()
        lock.toggle(playerID: idB, currentPlayerID: idB, scene: s1)
        lock.playerEnded(id: idA, scene: s1)
        #expect(lock.supportedMask(for: s1) == .landscape)
        #expect(requester.requests.count == 1)
    }

    @Test func staleControllerButtonIsANoOp() {
        let (lock, requester) = make()
        lock.toggle(playerID: idA, currentPlayerID: idB, scene: s1)
        #expect(requester.requests.isEmpty)
    }

    @Test func denialRollsTheMaskBackWithoutRequestingGeometry() {
        let (lock, requester) = make()
        lock.toggle(playerID: idA, currentPlayerID: idA, scene: s1)
        requester.deny(0)
        #expect(lock.supportedMask(for: s1) == .allButUpsideDown)
        #expect(requester.requests.last == .init(scene: s1, supported: .allButUpsideDown, requested: nil))
        lock.playerEnded(id: idA, scene: s1)
        #expect(requester.requests.count == 2)
    }

    @Test func lateDenialNeverTouchesANewerPlayersOverride() {
        let (lock, requester) = make()
        lock.toggle(playerID: idA, currentPlayerID: idA, scene: s1)
        lock.playerEnded(id: idA, scene: s1)
        lock.toggle(playerID: idB, currentPlayerID: idB, scene: s1)
        let before = requester.requests.count
        requester.deny(0)
        #expect(lock.supportedMask(for: s1) == .landscape)
        #expect(requester.requests.count == before)
        requester.deny(2)
        #expect(lock.supportedMask(for: s1) == .allButUpsideDown)
    }

    @Test func requestsGoToThePlayersOwnSceneAndLeaveTheOtherUntouched() {
        let (lock, requester) = make()
        lock.toggle(playerID: idA, currentPlayerID: idA, scene: s2)
        #expect(requester.requests.map(\.scene) == [s2])
        #expect(lock.supportedMask(for: s2) == .landscape)
        #expect(lock.supportedMask(for: s1) == .allButUpsideDown)
        #expect(lock.supportedMask(for: nil) == .allButUpsideDown)
        lock.playerEnded(id: idA, scene: s2)
        #expect(requester.requests.map(\.scene) == [s2, s2])
        #expect(lock.supportedMask(for: s2) == .allButUpsideDown)
    }

    @Test func deniedRotateInOnOneSceneRollsBackWhileAnotherScenesOverrideStays() {
        let (lock, requester) = make()
        lock.toggle(playerID: idA, currentPlayerID: idA, scene: s1)  // request 0
        lock.toggle(playerID: idB, currentPlayerID: idB, scene: s2)  // request 1
        requester.deny(0)
        #expect(lock.supportedMask(for: s1) == .allButUpsideDown)
        #expect(lock.supportedMask(for: s2) == .landscape)
        requester.deny(1)
        #expect(lock.supportedMask(for: s2) == .allButUpsideDown)
    }

    @Test func sameControllerInTwoScenesClosesOnlyTheDismissedOne() {
        let (lock, requester) = make()
        lock.toggle(playerID: idA, currentPlayerID: idA, scene: s1)
        lock.toggle(playerID: idA, currentPlayerID: idA, scene: s2)
        lock.playerEnded(id: idA, scene: s2)
        #expect(lock.supportedMask(for: s2) == .allButUpsideDown)
        #expect(lock.supportedMask(for: s1) == .landscape)
        #expect(requester.requests.last == .init(scene: s2, supported: .allButUpsideDown, requested: .portrait))
        lock.playerEnded(id: idA, scene: nil)  // a detached view with no scene restores nothing
        #expect(lock.supportedMask(for: s1) == .landscape)
    }

    @Test func unavailableGeometryKeepsThePortraitObligation() {
        for unavailable in [nil, UIInterfaceOrientation.unknown] {
            let (lock, requester) = make()
            rotateIn(lock, requester, id: idA, scene: s1)
            lock.toggle(playerID: idA, currentPlayerID: idA, scene: s1)  // denied out
            requester.orientations[s1] = unavailable
            lock.refresh(scene: s1)
            #expect(lock.isLandscape(in: s1))  // last known state
            let before = requester.requests.count
            lock.playerEnded(id: idA, scene: s1)
            #expect(requester.requests.count == before + 1)
            #expect(requester.requests.last == .init(scene: s1, supported: .allButUpsideDown, requested: .portrait))
        }
    }

    @Test func eachSceneReadsItsOwnOrientation() {
        let (lock, requester) = make(orientation: .landscapeLeft)
        requester.orientations[s2] = .portrait
        lock.refresh(scene: s1)
        lock.refresh(scene: s2)
        #expect(lock.isLandscape(in: s1))
        #expect(!lock.isLandscape(in: s2))
    }

    @Test func iPadKeepsEveryOrientationAndOffersNoRotate() {
        let (lock, requester) = make(phone: false)
        #expect(!lock.offersRotate)
        #expect(lock.supportedMask(for: s1) == .all)
        lock.toggle(playerID: idA, currentPlayerID: idA, scene: s1)
        #expect(requester.requests.isEmpty)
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
        #expect(PlayerControlRowLayout.rows(widths: widths, available: 370) == [0..<6])
    }

    @Test func fewControlsKeepTheNormalSpacing() {
        let widths = [CGFloat](repeating: 58, count: 4)
        #expect(PlayerControlRowLayout.spacing(widths: widths, available: 370) == 16)
    }

    @Test func exactFitStaysOneRow() {
        let widths = [CGFloat](repeating: 58, count: 6)
        #expect(PlayerControlRowLayout.rows(widths: widths, available: 348) == [0..<6])
    }

    @Test func displayZoomWidthWrapsToTwoRowsKeepingFitFillBesideRotate() {
        let widths = [CGFloat](repeating: 58, count: 6)  // 320 pt screen − 32 padding = 288
        #expect(PlayerControlRowLayout.rows(widths: widths, available: 288) == [0..<3, 3..<6])
        let five = [CGFloat](repeating: 58, count: 5)
        #expect(PlayerControlRowLayout.rows(widths: five, available: 250) == [0..<3, 3..<5])
    }

    @Test func spacingNeverGoesNegative() {
        let widths = [CGFloat](repeating: 58, count: 7)
        #expect(PlayerControlRowLayout.spacing(widths: widths, available: 300) == 0)
    }
}

@MainActor
@Suite struct PlayerControlRowPlacementTests {
    private final class Frames { var values: [Int: CGRect] = [:] }

    private func placed(count: Int, screenWidth: CGFloat) async throws -> [CGRect] {
        let frames = Frames()
        let root = PlayerControlRowLayout {
            ForEach(0..<count, id: \.self) { index in
                Color.clear.frame(width: 58, height: 58)
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frames.values[index] = $0 }
            }
        }
        .padding(16)
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: screenWidth, height: 480))
        window.rootViewController = UIHostingController(rootView: root)
        window.isHidden = false
        defer { window.isHidden = true }
        try await Task.sleep(for: .milliseconds(400))
        return (0..<count).compactMap { frames.values[$0] }
    }

    @Test func sixControlsStayOnScreenAt402() async throws {
        let rects = try await placed(count: 6, screenWidth: 402)
        #expect(rects.count == 6)
        #expect(rects.allSatisfy { $0.minX >= 0 && $0.maxX <= 402 })
        #expect(Set(rects.map(\.minY)).count == 1)
    }

    @Test func sixControlsStayOnScreenAt320InTwoRows() async throws {
        let rects = try await placed(count: 6, screenWidth: 320)
        #expect(rects.count == 6)
        #expect(rects.allSatisfy { $0.minX >= 0 && $0.maxX <= 320 && $0.width >= 44 && $0.height >= 44 })
        #expect(Set(rects.map(\.minY)).count == 2)
        #expect(rects[4].minY == rects[5].minY)  // Fit/Fill beside Rotate
    }
}
