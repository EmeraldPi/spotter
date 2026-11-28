import AetherEngine

/// The single options policy for live channel playback: live-only (no DVR/timeshift), fast join, host-owned retries
/// via `liveSourceReset`, nothing scrub-related. Subtitles are declared natively only for the PiP policy.
enum PlaybackLoadOptions {
    static func live(role: PlaybackOutputRole, autoplay: Bool) -> LoadOptions {
        live(role: role, autoplay: autoplay, policy: .standard)
    }

    static func live(role: PlaybackOutputRole, autoplay: Bool, policy: PlaybackSessionPolicy) -> LoadOptions {
        var options = LoadOptions()
        options.isLive = true
        options.dvrWindowSeconds = nil
        options.nativeRemoteHLS = false
        options.liveJoinProfile = .fastZap
        options.liveJoinStartsImmediately = true
        options.hostRetriesExhaustedLiveReplay = false
        options.httpHeaders = [:]
        options.maxConcurrentSourceRequests = nil
        options.externalSubtitles = []
        options.preferredSubtitleLanguages = []
        options.nativeSubtitlePreferredLanguages = []
        options.initialSubtitleTrackID = nil
        // Lazy renditions only: they let a pick survive PiP/AirPlay where the engine can serve them.
        options.prepareNativeSubtitles = policy == .pictureInPicture
        options.eagerNativeSubtitleReaders = false
        options.serveIFramePlaylist = false
        options.generatesBackgroundScrubPreviews = false
        options.sharedOutputRole = role == .primary ? .primary : .secondary
        options.autoplay = autoplay
        return options
    }
}
