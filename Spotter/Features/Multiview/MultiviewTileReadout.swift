import Foundation

/// Text for a Multiview tile: the VoiceOver label. Pure, so it is testable without
/// rendering. A blank playlist name adds nothing (no dangling separator).
enum MultiviewTileReadout {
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
