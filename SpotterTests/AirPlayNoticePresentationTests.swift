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
}
