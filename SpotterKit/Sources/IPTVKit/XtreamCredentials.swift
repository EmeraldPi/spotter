import Foundation

public struct XtreamCredentials: Sendable, CustomStringConvertible, CustomDebugStringConvertible {
    public let server: URL
    public let username: String
    public let password: String

    public init(server: URL, username: String, password: String) {
        self.server = server
        self.username = username
        self.password = password
    }

    /// Never reveals the server, username or password.
    public var description: String { "XtreamCredentials(redacted)" }
    public var debugDescription: String { description }
}
