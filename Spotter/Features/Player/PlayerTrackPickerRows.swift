import Foundation
import Playback

/// Builds picker rows from sanitized track facts. Titles come only from `PlaybackTrackLabel`, never from an
/// engine-supplied name.
enum PlayerTrackPickerRows {
    /// The subtitle picker's footer. Shown only when captions cannot be handed to AVKit (OD1-A). The software route
    /// composites text cues into its Picture in Picture frames whatever the native renditions say, so the wording
    /// there is qualified; a TV (external video) never gets them. The OD1-A handoff rule itself is unchanged.
    static func subtitleFooter(ownership: PlaybackSubtitleOwnership, route: PlaybackVideoRoute) -> String? {
        guard ownership == .unavailableOffDevice else { return nil }
        if route == .software { return "Text subtitles may show in Picture in Picture on this stream. They don't show on a TV." }
        return "Subtitles don't show in Picture in Picture or on a TV for this stream."
    }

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
