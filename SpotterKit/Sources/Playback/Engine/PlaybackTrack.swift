/// One audio or subtitle track as the app may show it. Carries no engine-supplied name: a track's own `name` can
/// hold anything, so rows are built from language, codec and channels only.
public struct PlaybackTrack: Equatable, Identifiable, Sendable {
    public let id: Int
    public let language: String?
    public let codec: String?
    public let channels: Int
    public let isDefault: Bool
    public let isForced: Bool
    public let isHearingImpaired: Bool
    public let isNativelyRendered: Bool

    public init(
        id: Int, language: String?, codec: String?, channels: Int, isDefault: Bool, isForced: Bool,
        isHearingImpaired: Bool, isNativelyRendered: Bool
    ) {
        self.id = id
        self.language = language
        self.codec = codec
        self.channels = channels
        self.isDefault = isDefault
        self.isForced = isForced
        self.isHearingImpaired = isHearingImpaired
        self.isNativelyRendered = isNativelyRendered
    }

    /// Builds a track from raw engine strings; anything outside the positive grammars becomes nil.
    public static func sanitized(
        id: Int, rawLanguage: String?, rawCodec: String?, channels: Int, isDefault: Bool, isForced: Bool,
        isHearingImpaired: Bool, isNativelyRendered: Bool
    ) -> PlaybackTrack {
        PlaybackTrack(
            id: id, language: PlaybackFactSanitizer.languageTag(rawLanguage),
            codec: PlaybackFactSanitizer.codec(rawCodec), channels: max(0, channels), isDefault: isDefault,
            isForced: isForced, isHearingImpaired: isHearingImpaired, isNativelyRendered: isNativelyRendered)
    }
}
