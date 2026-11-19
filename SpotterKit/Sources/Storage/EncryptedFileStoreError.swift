import Foundation

public enum EncryptedFileStoreError: Error, Equatable, Sendable {
    /// The file exists but couldn't be decrypted or decoded (wrong key or corruption).
    case unreadable
}
