import Foundation

/// Fixed-copy source errors. Messages never interpolate URLs or credentials.
public enum SourceProblem: Error, Equatable, Codable, Hashable, Sendable {
    case invalidAddress
    case credentialsMissing
    case unreachable
    case unauthorized
    case accountExpired(Date?)
    case accountDisabled
    case connectionLimit
    case notAPlaylist
    case empty
    case guideUnavailable
    case guideUnreadable
    case storage

    public var message: String {
        switch self {
        case .invalidAddress: "Enter a full address, like http://example.com:8080."
        case .credentialsMissing: "Re-enter this source's login. It isn't on this device anymore."
        case .unreachable: "Couldn't reach the server."
        case .unauthorized: "The username or password was rejected."
        case .accountExpired(let date):
            if let date {
                "This account expired on \(date.formatted(date: .abbreviated, time: .omitted))."
            } else {
                "This account has expired."
            }
        case .accountDisabled: "This account is disabled."
        case .connectionLimit: "The provider says too many devices are connected."
        case .notAPlaylist: "That address didn't return an M3U playlist."
        case .empty: "No live channels were found."
        case .guideUnavailable: "The TV guide couldn't be downloaded."
        case .guideUnreadable: "The TV guide couldn't be read."
        case .storage: "Spotter couldn't save this source on your device."
        }
    }
}
