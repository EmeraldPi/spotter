import Playback
import Testing
@testable import Spotter

@Suite struct AirPlayNoticePresentationTests {
    @Test func noNoticeWhilePictureMoves() {
        #expect(AirPlayNoticePresentation.make(.none) == nil)
        #expect(
            AirPlayNoticePresentation.make(
                PlaybackAirPlayState(pictureStaysLocal: false, pictureCanMoveToReceiver: true)) == nil)
    }

    @Test func noticeWithoutActionWhenCodecCannotMove() {
        let notice = AirPlayNoticePresentation.make(
            PlaybackAirPlayState(pictureStaysLocal: true, pictureCanMoveToReceiver: false))
        #expect(notice != nil)
        #expect(notice?.actionTitle == nil)
        #expect(notice?.message.isEmpty == false)
    }

    @Test func cannotMoveSaysSoundOnlyAndOffersMirroringFallback() {
        let notice = AirPlayNoticePresentation.make(
            PlaybackAirPlayState(pictureStaysLocal: true, pictureCanMoveToReceiver: false), movePending: false)
        #expect(notice?.message == "This stream's video can't play on AirPlay. Sound only.")
        #expect(notice?.hint == "Use Screen Mirroring in Control Center.")
        #expect(notice?.actionTitle == nil)
    }

    @Test func pendingAutomaticMoveHidesTheButton() {
        let movable = PlaybackAirPlayState(pictureStaysLocal: true, pictureCanMoveToReceiver: true)
        let pending = AirPlayNoticePresentation.make(movable, movePending: true)
        #expect(pending != nil)
        #expect(pending?.actionTitle == nil)
        #expect(pending?.hint == nil)
        #expect(AirPlayNoticePresentation.make(movable, movePending: false)?.actionTitle == "Show on AirPlay")
    }

    @Test func noticeWithShowOnTVWhileMovable() {
        let notice = AirPlayNoticePresentation.make(
            PlaybackAirPlayState(pictureStaysLocal: true, pictureCanMoveToReceiver: true))
        #expect(notice?.actionTitle == "Show on AirPlay")
    }

    @Test func copyIsReceiverNeutral() {
        for movable in [true, false] {
            let notice = AirPlayNoticePresentation.make(
                PlaybackAirPlayState(pictureStaysLocal: true, pictureCanMoveToReceiver: movable))
            let text = (notice?.message ?? "") + (notice?.actionTitle ?? "")
            #expect(!text.contains("TV"))
            #expect(text.contains("AirPlay"))
        }
    }

    @Test func onReceiverCopyIsReceiverNeutral() {
        let notice = AirPlayNoticePresentation.make(.none, externalVideoActive: true)
        let text = (notice?.message ?? "") + (notice?.actionTitle ?? "")
        #expect(!text.contains("TV"))
        #expect(text.contains("AirPlay"))
    }

    @Test func receiverShowingVideoNamesAirPlay() {
        let notice = AirPlayNoticePresentation.make(.none, externalVideoActive: true)
        #expect(notice?.message == "This video is playing on AirPlay.")
        #expect(notice?.actionTitle == nil)
        #expect(notice?.hint == nil)
    }

    @Test func externalVideoWinsOverMovableFlags() {
        let movable = PlaybackAirPlayState(pictureStaysLocal: true, pictureCanMoveToReceiver: true)
        let notice = AirPlayNoticePresentation.make(movable, externalVideoActive: true)
        #expect(notice?.message == "This video is playing on AirPlay.")
        #expect(notice?.actionTitle == nil)
    }
}
