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
        #expect(notice?.actionTitle == "Show on TV")
    }
}
