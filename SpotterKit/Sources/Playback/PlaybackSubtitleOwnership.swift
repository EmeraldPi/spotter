/// Who draws the selected subtitle. Captions follow the pick only where they can be shown truthfully (OD1-A): the
/// native (AVKit) rendition is used only when it exists, is ready, and its default rendition is in the pick's
/// language. Otherwise the viewer is told; a wrong-language caption is never shown.
public enum PlaybackSubtitleOwnership: Equatable, Sendable {
    case overlay, native, unavailableOffDevice, none

    public static func resolve(
        selected: PlaybackTrack?, pipActive: Bool, externalVideo: Bool, route: PlaybackVideoRoute,
        renditions: [PlaybackNativeRendition], defaultOrdinal: Int?, ready: Bool
    ) -> PlaybackSubtitleOwnership {
        guard let selected else { return .none }
        guard pipActive || externalVideo else {
            return route == .remoteBypass || selected.isNativelyRendered ? .none : .overlay
        }
        if ready, let defaultOrdinal,
            let rendition = renditions.first(where: { $0.ordinal == defaultOrdinal }),
            PlaybackLanguageIdentity.equal(rendition.language, selected.language)
        {
            return .native
        }
        return .unavailableOffDevice
    }
}
