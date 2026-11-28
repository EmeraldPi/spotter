/// One native (AVKit-drawn) subtitle rendition. Its display name is never carried.
public struct PlaybackNativeRendition: Equatable, Sendable {
    public let ordinal: Int
    public let language: String?

    public init(ordinal: Int, language: String?) {
        self.ordinal = ordinal
        self.language = PlaybackFactSanitizer.languageTag(language)
    }
}
