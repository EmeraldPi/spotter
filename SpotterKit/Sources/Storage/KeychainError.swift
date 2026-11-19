import Foundation

/// A Keychain failure. Carries only the status code — never the account or data.
public struct KeychainError: Error, Equatable, Sendable {
    public let status: OSStatus

    public init(status: OSStatus) {
        self.status = status
    }
}
