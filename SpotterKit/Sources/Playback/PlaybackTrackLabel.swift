import Foundation

/// Builds the picker row text for a track from sanitized facts only: language, channels, codec and flags.
/// A track's own engine name never reaches this type, so a row can only read what the grammars allowed.
public enum PlaybackTrackLabel {
    public static func text(for track: PlaybackTrack, kind: PlaybackTrackKind, position: Int, locale: Locale) -> String {
        let language = track.language.flatMap { languageName($0, locale: locale) }
        var parts: [String] = []
        switch kind {
        case .audio:
            if let language { parts.append(language) }
            if let channels = channelText(track.channels) { parts.append(channels) }
            if let codec = track.codec { parts.append(codec) }
        case .subtitle:
            if let language { parts.append(language) }
            if track.isForced { parts.append("Forced") }
            if track.isHearingImpaired { parts.append("SDH") }
            if language == nil {
                parts.insert("Track \(position)", at: 0)
                if let codec = track.codec { parts.append(codec) }
            }
        }
        return parts.isEmpty ? "Track \(position)" : parts.joined(separator: " · ")
    }

    /// The localized language name, nil when the tag does not resolve.
    static func languageName(_ tag: String, locale: Locale) -> String? {
        guard let primary = tag.split(separator: "-").first,
            let alpha2 = Locale.LanguageCode(String(primary).lowercased()).identifier(.alpha2)
        else { return nil }
        return locale.localizedString(forLanguageCode: alpha2)
    }

    private static func channelText(_ channels: Int) -> String? {
        switch channels {
        case ..<1: nil
        case 1: "Mono"
        case 2: "Stereo"
        case 6: "5.1"
        case 8: "7.1"
        default: "\(channels) channels"
        }
    }
}
