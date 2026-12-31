/// The engine settings a session policy implies. Pure data, so the policy table is testable without an engine.
public struct PlaybackEngineConfiguration: Equatable, Sendable {
    public let backgroundPlaybackEnabled: Bool
    public let backgroundTeardownGraceSeconds: Double
    public let ownsNowPlaying: Bool
    public let rendererAudioSessionActivationEnabled: Bool
    public let deactivatesAudioSessionOnStop: Bool
    public let maximumSubtitleOffsetSeconds: Double

    public static func make(for policy: PlaybackSessionPolicy) -> PlaybackEngineConfiguration {
        switch policy {
        case .standard, .mediaReporting:
            PlaybackEngineConfiguration(
                backgroundPlaybackEnabled: false, backgroundTeardownGraceSeconds: 0, ownsNowPlaying: false,
                rendererAudioSessionActivationEnabled: false, deactivatesAudioSessionOnStop: false,
                maximumSubtitleOffsetSeconds: 0)
        case .pictureInPicture:
            PlaybackEngineConfiguration(
                backgroundPlaybackEnabled: true, backgroundTeardownGraceSeconds: 15, ownsNowPlaying: true,
                rendererAudioSessionActivationEnabled: false, deactivatesAudioSessionOnStop: false,
                maximumSubtitleOffsetSeconds: 0)
        }
    }
}
