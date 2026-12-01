import Foundation

/// The only source fields that can raise a conflict row (D5): the connection-defining ones.
public enum SyncConflictField: String, Codable, Sendable {
    case name
    case kind
    case xtreamServer
    case xtreamUsername
}
