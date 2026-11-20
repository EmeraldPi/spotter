/// A TV network a game is broadcast on, as a stable key plus a display name.
public struct NetworkRef: Codable, Sendable, Hashable {
    public let key: String
    public let displayName: String

    public init(key: String, displayName: String) {
        self.key = key
        self.displayName = displayName
    }
}
