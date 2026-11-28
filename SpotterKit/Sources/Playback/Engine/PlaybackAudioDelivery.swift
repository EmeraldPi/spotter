/// How the audio reaches the renderer, a typed engine fact.
public enum PlaybackAudioDelivery: Sendable, Equatable {
    case none, noAudioInSource, streamCopy, bridged, decoded, droppedNoPipeline, playerManaged
}
