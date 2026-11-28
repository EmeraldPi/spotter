/// The picture format, mirrored from the engine's published format without the engine type.
public enum PlaybackVideoFormat: Sendable, Equatable {
    case sdr, hdr10, hdr10Plus, dolbyVision, hlg
}
