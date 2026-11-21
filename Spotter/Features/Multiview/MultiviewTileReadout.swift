import Foundation

/// Text for a Multiview tile: the visible detail line and the VoiceOver label. Pure, so it is testable without
/// rendering. A blank playlist name adds nothing (no dangling separator).
enum MultiviewTileReadout {
    /// "<score> · <playlist>", or just the score when the playlist name is blank.
    static func detail(scoreText: String, sourceName: String) -> String {
        let source = sourceName.trimmingCharacters(in: .whitespacesAndNewlines)
        return source.isEmpty ? scoreText : "\(scoreText) · \(source)"
    }

    /// Channel, score, playlist, then any non-playing status, comma separated.
    static func accessibilityLabel(
        channelName: String, scoreText: String, sourceName: String, statusText: String?
    ) -> String {
        var parts = [channelName, scoreText]
        let source = sourceName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !source.isEmpty { parts.append("Playlist \(source)") }
        if let statusText { parts.append(statusText) }
        return parts.joined(separator: ", ")
    }
}
