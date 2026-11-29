import Foundation
import Playback
import Testing
@testable import Spotter

@Suite struct PlayerTrackPickerRowsTests {
    private let en = Locale(identifier: "en_US")

    private func track(_ id: Int, _ lang: String?, codec: String? = nil, channels: Int = 0) -> PlaybackTrack {
        PlaybackTrack(
            id: id, language: lang, codec: codec, channels: channels, isDefault: false, isForced: false,
            isHearingImpaired: false, isNativelyRendered: false)
    }

    @Test func subtitleRowsStartWithOff() {
        let rows = PlayerTrackPickerRows.subtitles([track(3, "eng"), track(4, "fra")], selected: nil, locale: en)
        #expect(rows.map(\.title) == ["Off", "English", "French"])
        #expect(rows.map(\.id) == [nil, 3, 4])
        #expect(rows[0].isSelected)
    }

    @Test func audioRowsHaveNoOff() {
        let rows = PlayerTrackPickerRows.audio([track(1, "eng", channels: 2)], selected: 1, canSelect: true, locale: en)
        #expect(rows.map(\.title) == ["English · Stereo"])
    }

    @Test func selectedRowIsMarked() {
        let rows = PlayerTrackPickerRows.subtitles([track(3, "eng"), track(4, "fra")], selected: 4, locale: en)
        #expect(rows.map(\.isSelected) == [false, false, true])
        let audio = PlayerTrackPickerRows.audio([track(1, "eng"), track(2, "fra")], selected: 1, canSelect: true, locale: en)
        #expect(audio.map(\.isSelected) == [true, false])
    }

    @Test func readOnlyAudioRowsAreDisabled() {
        let rows = PlayerTrackPickerRows.audio([track(1, "eng"), track(2, "fra")], selected: 1, canSelect: false, locale: en)
        #expect(rows.count == 2)
        #expect(rows.allSatisfy { !$0.isEnabled })
        #expect(PlayerTrackPickerRows.audio([track(1, "eng")], selected: 1, canSelect: true, locale: en).allSatisfy { $0.isEnabled })
    }

    @Test func rowTitlesNeverCarryHostileText() {
        let hostile = [1, 2].map {
            PlaybackTrack.sanitized(
                id: $0, rawLanguage: "http://evil/x?token=1", rawCodec: "Bearer a@b", channels: 0, isDefault: false,
                isForced: false, isHearingImpaired: false, isNativelyRendered: false)
        }
        let rows = PlayerTrackPickerRows.subtitles(hostile, selected: nil, locale: en) + PlayerTrackPickerRows.audio(hostile, selected: nil, canSelect: true, locale: en)
        #expect(rows.map(\.title) == ["Off", "Track 1", "Track 2", "Track 1", "Track 2"])
        for row in rows {
            #expect(!row.title.contains("://") && !row.title.contains("@") && !row.title.contains("Bearer"))
        }
    }

    @Test func selectedTitleNamesThePickForTheButtonValue() {
        let subs = PlayerTrackPickerRows.subtitles([track(3, "eng"), track(4, "fra")], selected: 4, locale: en)
        #expect(PlayerTrackPickerRows.selectedTitle(subs) == "French")
        #expect(PlayerTrackPickerRows.selectedTitle(PlayerTrackPickerRows.subtitles([track(3, "eng")], selected: nil, locale: en)) == "Off")
        let audio = PlayerTrackPickerRows.audio([track(1, "eng", codec: "eac3", channels: 6), track(2, nil, codec: "ac3", channels: 2)], selected: 2, canSelect: true, locale: en)
        #expect(PlayerTrackPickerRows.selectedTitle(audio) == "Stereo · ac3")
        #expect(PlayerTrackPickerRows.selectedTitle([]) == nil)
    }

    @Test func subtitleFooterIsQualifiedByRoute() {
        let live = PlayerTrackPickerRows.subtitleFooter(ownership: .unavailableOffDevice, route: .loopback)
        #expect(live == "Subtitles don't show in Picture in Picture or on a TV for this stream.")
        let software = PlayerTrackPickerRows.subtitleFooter(ownership: .unavailableOffDevice, route: .software)
        #expect(software?.contains("may show in Picture in Picture") == true)
        #expect(software != live)
        #expect(PlayerTrackPickerRows.subtitleFooter(ownership: .overlay, route: .software) == nil)
        #expect(PlayerTrackPickerRows.subtitleFooter(ownership: .native, route: .loopback) == nil)
        #expect(PlayerTrackPickerRows.subtitleFooter(ownership: .none, route: .loopback) == nil)
    }
}
