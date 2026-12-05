import Foundation

/// The effective sync consent as the secrets service reads it. The coordinator flips it together with the
/// Keychain policy: turning sync OFF clears it before the policy changes, turning it ON sets it after, so while
/// the two disagree the service treats sync as OFF (a local-only delete, nothing uploaded).
final class SyncConsentBox: @unchecked Sendable {
    private let lock = NSLock()
    private var enabled = false

    var isEnabled: Bool {
        get { lock.withLock { enabled } }
        set { lock.withLock { enabled = newValue } }
    }
}
