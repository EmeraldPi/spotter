/// What an engine driver reports. Deliberately carries no raw message or URL payload.
public enum PlaybackEngineEvent: Sendable {
    case status(PlaybackStatus)
    case failed(PlaybackProblem)
    case liveSourceReset
    case liveResumeClamped
    case subtitleTracks([PlaybackTrack], selectedID: Int?)
    case audioTracks([PlaybackTrack], selectedID: Int?)
    case mediaFacts(PlaybackMediaFacts)
    case airPlay(PlaybackAirPlayState)
    case externalVideo(Bool)
    /// The picture source object changed identity (nil → native, native → software, any replacement).
    case pictureSourceChanged
    case nativeSubtitles(renditions: [PlaybackNativeRendition], defaultOrdinal: Int?, ready: Bool)
    case systemCaptionRequest(language: String?)
    case remoteCommand(PlaybackRemoteCommand)
}
