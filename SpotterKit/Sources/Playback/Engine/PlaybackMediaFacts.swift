/// Read-only facts about what is playing. Strings are sanitized before they get here.
public struct PlaybackMediaFacts: Equatable, Sendable {
    public let videoCodec: String?
    public let codedWidth: Int?
    public let codedHeight: Int?
    public let pixelAspectRatio: Double
    public let presentedFormat: PlaybackVideoFormat?
    public let sourceFormat: PlaybackVideoFormat?
    public let audioDecoderLabel: String?
    public let audioDelivery: PlaybackAudioDelivery
    public let route: PlaybackVideoRoute

    /// A dimension of 0 (or less) becomes nil; a pixel aspect ratio that is not a positive finite number becomes 1.
    public init(
        videoCodec: String?, codedWidth: Int?, codedHeight: Int?, pixelAspectRatio: Double,
        presentedFormat: PlaybackVideoFormat?, sourceFormat: PlaybackVideoFormat?, audioDecoderLabel: String?,
        audioDelivery: PlaybackAudioDelivery, route: PlaybackVideoRoute
    ) {
        self.videoCodec = videoCodec
        self.codedWidth = codedWidth.flatMap { $0 > 0 ? $0 : nil }
        self.codedHeight = codedHeight.flatMap { $0 > 0 ? $0 : nil }
        self.pixelAspectRatio = pixelAspectRatio.isFinite && pixelAspectRatio > 0 ? pixelAspectRatio : 1
        self.presentedFormat = presentedFormat
        self.sourceFormat = sourceFormat
        self.audioDecoderLabel = audioDecoderLabel
        self.audioDelivery = audioDelivery
        self.route = route
    }

    public static let unknown = PlaybackMediaFacts(
        videoCodec: nil, codedWidth: nil, codedHeight: nil, pixelAspectRatio: 1, presentedFormat: nil,
        sourceFormat: nil, audioDecoderLabel: nil, audioDelivery: .none, route: .none)
}
