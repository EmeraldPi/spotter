import Playback
import SpotterModels

/// The only facts the player ever shows about a stream: an allowlist, so no URL, header, credential or raw error
/// can reach the screen through here.
enum StreamInfoRows {
    static func values(for candidate: PlaybackCandidate) -> [(label: String, value: String)] {
        [
            ("Channel", candidate.channel.name),
            ("Source", candidate.sourceName),
            ("Quality", qualityText(candidate.channel.quality)),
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
}
