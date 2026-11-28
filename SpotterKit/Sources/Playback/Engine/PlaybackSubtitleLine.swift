import CoreGraphics

/// One subtitle line for the host overlay. Not `Sendable` (it can hold a `CGImage`); it stays on the main actor.
public struct PlaybackSubtitleLine: Identifiable {
    public enum Content {
        case text(String)
        case image(CGImage, position: CGRect)
    }

    public let id: Int
    public let start: Double
    public let end: Double
    public let content: Content

    public init(id: Int, start: Double, end: Double, content: Content) {
        self.id = id
        self.start = start
        self.end = end
        self.content = content
    }
}
