import Foundation
import Playback
import SpotterModels

/// The only facts the player ever shows about a stream: an allowlist, so no URL, header, credential or raw error
/// can reach the screen through here.
enum StreamInfoRows {
    /// The three rows tvOS shows.
    static func values(for candidate: PlaybackCandidate) -> [(label: String, value: String)] {
        [
            ("Channel", candidate.channel.name),
            ("Source", candidate.sourceName),
            ("Quality", qualityText(candidate.channel.quality)),
        ]
    }

    /// The iOS sheet: the three rows plus what the engine reports about the picture and the audio. Names the user's
    /// playlist supplied pass the same positive filter as Now Playing, and the media rows are engine facts that
    /// already passed their grammars at the adapter.
    static func values(
        for candidate: PlaybackCandidate, facts: PlaybackMediaFacts, locale: Locale
    ) -> [(label: String, value: String)] {
        let secrets = PlaybackDisplayText.secrets(in: candidate.channel.streamURL)
        return [
            ("Channel", PlaybackDisplayText.safe(candidate.channel.name, knownSecrets: secrets) ?? "Live stream"),
            ("Source", PlaybackDisplayText.safe(candidate.sourceName, knownSecrets: secrets) ?? "Source"),
            ("Quality", qualityText(candidate.channel.quality)),
            ("Video", videoText(facts, locale: locale)),
            ("Format", formatText(presented: facts.presentedFormat, source: facts.sourceFormat)),
            ("Audio", audioText(facts)),
        ]
    }

    static func qualityText(_ quality: StreamQuality) -> String {
        switch quality {
        case .uhd: "4K"
        case .fhd: "FHD"
        case .hd: "HD"
        case .sd: "SD"
        case .unknown: "Unknown"
        }
    }

    static func videoText(_ facts: PlaybackMediaFacts, locale: Locale) -> String {
        var parts: [String] = []
        if let codec = facts.videoCodec { parts.append(codec) }
        if let width = facts.codedWidth, let height = facts.codedHeight { parts.append("\(width) × \(height)") }
        guard !parts.isEmpty else { return "Unknown" }
        var text = parts.joined(separator: " · ")
        if facts.pixelAspectRatio != 1 {
            text += " · PAR \(facts.pixelAspectRatio.formatted(.number.precision(.fractionLength(2)).locale(locale)))"
        }
        return text
    }

    static func formatText(presented: PlaybackVideoFormat?, source: PlaybackVideoFormat?) -> String {
        switch (presented, source) {
        case (nil, nil): "Unknown"
        case (let presented?, nil): name(presented)
        case (nil, let source?): "Unknown ← \(name(source))"
        case (let presented?, let source?): presented == source ? name(presented) : "\(name(presented)) ← \(name(source))"
        }
    }

    static func audioText(_ facts: PlaybackMediaFacts) -> String {
        switch facts.audioDelivery {
        case .droppedNoPipeline: "Video only (audio couldn't play)"
        case .noAudioInSource: "No audio"
        default: facts.audioDecoderLabel ?? PlaybackFactSanitizer.audioFallback(facts.audioDelivery)
        }
    }

    private static func name(_ format: PlaybackVideoFormat) -> String {
        switch format {
        case .sdr: "SDR"
        case .hdr10: "HDR10"
        case .hdr10Plus: "HDR10+"
        case .dolbyVision: "Dolby Vision"
        case .hlg: "HLG"
        }
    }
}
