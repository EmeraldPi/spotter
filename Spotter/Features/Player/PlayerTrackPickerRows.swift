import Foundation
import Playback

/// Builds picker rows from sanitized track facts. Titles come only from `PlaybackTrackLabel`, never from an
/// engine-supplied name.
enum PlayerTrackPickerRows {
    static let readOnlyAudioFooter = "This stream's player chooses the audio track."

    /// The selected row's title: the value a track button announces. nil when no row is selected.
    static func selectedTitle(_ rows: [PlayerTrackPickerRow]) -> String? { rows.first(where: \.isSelected)?.title }

    /// Subtitle rows start with Off.
    static func subtitles(_ tracks: [PlaybackTrack], selected: Int?, locale: Locale) -> [PlayerTrackPickerRow] {
        let off = PlayerTrackPickerRow(id: nil, title: "Off", isSelected: selected == nil, isEnabled: true)
        let rows = tracks.enumerated().map { index, track in
            PlayerTrackPickerRow(
                id: track.id, title: PlaybackTrackLabel.text(for: track, kind: .subtitle, position: index + 1, locale: locale),
                isSelected: track.id == selected, isEnabled: true)
        }
        return [off] + rows
    }

    /// Audio has no Off row. When `canSelect` is false every row is listed but disabled.
    static func audio(
        _ tracks: [PlaybackTrack], selected: Int?, canSelect: Bool, locale: Locale
    ) -> [PlayerTrackPickerRow] {
        tracks.enumerated().map { index, track in
            PlayerTrackPickerRow(
                id: track.id, title: PlaybackTrackLabel.text(for: track, kind: .audio, position: index + 1, locale: locale),
                isSelected: track.id == selected, isEnabled: canSelect)
        }
    }
}
