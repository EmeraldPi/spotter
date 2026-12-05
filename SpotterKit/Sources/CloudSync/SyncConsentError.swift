import Foundation

public enum SyncConsentError: Error, Equatable, Sendable {
    /// The Keychain flag could not be written, so the toggle was not applied.
    case flagNotWritable
}
