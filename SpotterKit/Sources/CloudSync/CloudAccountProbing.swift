import CryptoKit
import Foundation

public enum CloudAccountState: Sendable, Equatable {
    /// Signed in. The fingerprint is a SHA-256 of the archived identity token, so a changed account is
    /// detectable without storing anything identifying.
    case available(fingerprint: Data)
    case unavailable

    public static func identityDigest(ofArchivedToken archived: Data) -> Data {
        Data(SHA256.hash(data: archived))
    }
}

@MainActor
public protocol CloudAccountProbing {
    func current() async -> CloudAccountState
}
