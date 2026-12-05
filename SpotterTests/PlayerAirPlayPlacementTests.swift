import Playback
import Testing
@testable import Spotter

/// The on-receiver message lives centered in the status overlay; the inline notice between the control rows owns
/// only the stays-local states. The two homes never duplicate: at most one shows a notice at a time.
@Suite struct PlayerAirPlayPlacementTests {
    private let movable = PlaybackAirPlayState(pictureStaysLocal: true, pictureCanMoveToReceiver: true)
    private let stuck = PlaybackAirPlayState(pictureStaysLocal: true, pictureCanMoveToReceiver: false)

    @Test func overlayOwnsOnlyTheOnReceiverMessage() {
        let notice = PlayerAirPlayPlacement.overlayNotice(isExternalVideoActive: true)
        #expect(notice?.message == "This video is playing on AirPlay.")
        #expect(notice?.hint == nil)
        #expect(notice?.actionTitle == nil)
    }

    @Test func overlayShowsNothingWhileThePictureIsLocal() {
        #expect(PlayerAirPlayPlacement.overlayNotice(isExternalVideoActive: false) == nil)
    }

    @Test func inlineNoticeOwnsOnlyTheStaysLocalStates() {
        #expect(
            PlayerAirPlayPlacement.inlineNotice(airPlay: movable, movePending: false, isExternalVideoActive: false)?
                .actionTitle == "Show on AirPlay")
        #expect(
            PlayerAirPlayPlacement.inlineNotice(airPlay: stuck, movePending: false, isExternalVideoActive: false)?
                .actionTitle == nil)
        #expect(PlayerAirPlayPlacement.inlineNotice(airPlay: .none, movePending: false, isExternalVideoActive: false) == nil)
    }

    @Test func inlineNoticeNeverDuplicatesTheOverlay() {
        for state in [movable, stuck, .none] {
            for movePending in [false, true] {
                #expect(
                    PlayerAirPlayPlacement.inlineNotice(
                        airPlay: state, movePending: movePending, isExternalVideoActive: true) == nil)
            }
        }
    }

    @Test func atMostOneHomeShowsANotice() {
        let states: [PlaybackAirPlayState] = [movable, stuck, .none]
        for state in states {
            for movePending in [false, true] {
                for external in [false, true] {
                    let overlay = PlayerAirPlayPlacement.overlayNotice(isExternalVideoActive: external)
                    let inline = PlayerAirPlayPlacement.inlineNotice(
                        airPlay: state, movePending: movePending, isExternalVideoActive: external)
                    #expect(overlay == nil || inline == nil)
                }
            }
        }
    }
}
