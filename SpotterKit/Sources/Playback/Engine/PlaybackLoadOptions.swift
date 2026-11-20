import AetherEngine

/// The single options policy for live channel playback: live-only (no DVR/timeshift), fast join, host-owned retries
/// via `liveSourceReset`, nothing subtitle- or scrub-related.
enum PlaybackLoadOptions {
    static func live(role: PlaybackOutputRole, autoplay: Bool) -> LoadOptions {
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
        options.prepareNativeSubtitles = false
        options.eagerNativeSubtitleReaders = false
        options.serveIFramePlaylist = false
        options.generatesBackgroundScrubPreviews = false
        options.sharedOutputRole = role == .primary ? .primary : .secondary
        options.autoplay = autoplay
        return options
    }
}
