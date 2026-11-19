import Foundation

public struct XtreamAccount: Sendable, Equatable {
    public let expiresAt: Date?
    public let maxConnections: Int?
    public let activeConnections: Int?
    public let allowedFormats: [String]

    public init(expiresAt: Date? = nil, maxConnections: Int? = nil, activeConnections: Int? = nil, allowedFormats: [String] = []) {
        self.expiresAt = expiresAt
        self.maxConnections = maxConnections
        self.activeConnections = activeConnections
        self.allowedFormats = allowedFormats
    }
}
