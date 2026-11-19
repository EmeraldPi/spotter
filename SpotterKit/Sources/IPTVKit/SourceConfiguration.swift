import Foundation

public enum SourceConfiguration: Sendable {
    case m3u(url: URL, guideOverride: URL?)
    case xtream(XtreamCredentials, guideOverride: URL?)
}
