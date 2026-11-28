import AVFoundation
import AetherEngine

/// What a Picture in Picture controller can be built around. Not `Sendable`: both cases hold UI-bound objects.
public enum PlaybackPictureSource {
    case playerLayer(AVPlayerLayer)
    case sampleBuffer(SoftwarePiPSource)

    public var identity: ObjectIdentifier {
        switch self {
        case .playerLayer(let layer): ObjectIdentifier(layer)
        case .sampleBuffer(let source): ObjectIdentifier(source)
        }
    }
}
