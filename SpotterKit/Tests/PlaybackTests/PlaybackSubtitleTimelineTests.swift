import Testing
@testable import Playback

struct PlaybackSubtitleTimelineTests {
    private func line(_ id: Int, _ start: Double, _ end: Double) -> PlaybackSubtitleLine {
        PlaybackSubtitleLine(id: id, start: start, end: end, content: .text("l\(id)"))
    }

    private func frame(_ lines: [PlaybackSubtitleLine], _ t: Double?, follows: Bool = true) -> PlaybackSubtitleFrame {
        PlaybackSubtitleFrame(lines: lines, sourceTime: t, followsPicture: follows)
    }

    @Test func showsCuesCoveringSourceTime() {
        let visible = PlaybackSubtitleTimeline.visible(frame([line(1, 0, 5), line(2, 6, 9)], 3))
        #expect(visible.map(\.id) == [1])
    }

    @Test func endIsExclusive() {
        #expect(PlaybackSubtitleTimeline.visible(frame([line(1, 0, 5)], 5)).isEmpty)
        #expect(PlaybackSubtitleTimeline.visible(frame([line(1, 0, 5)], 0)).count == 1)
    }

    @Test func ordersByStartThenID() {
        let visible = PlaybackSubtitleTimeline.visible(frame([line(3, 2, 9), line(2, 1, 9), line(1, 1, 9)], 4))
        #expect(visible.map(\.id) == [1, 2, 3])
    }

    @Test func unknownSourceTimeShowsNothing() {
        #expect(PlaybackSubtitleTimeline.visible(frame([line(1, 0, 5)], nil)).isEmpty)
    }

    @Test func timeNotFollowingPictureHolds() {
        #expect(PlaybackSubtitleTimeline.visible(frame([line(1, 0, 5)], 3, follows: false)).isEmpty)
    }
}
