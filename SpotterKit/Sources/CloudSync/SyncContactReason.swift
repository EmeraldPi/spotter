/// Why the engine considers this device in contact with the iCloud key-value store (diagnostics and the pass gate).
public enum SyncContactReason: Sendable, Equatable {
    /// An `.initialSync` notification arrived since the last start or account switch.
    case initialSync
    /// A `.serverChange` or `.accountChange` notification arrived since the last start or account switch.
    case signal
    /// The local key-value cache already holds bytes for an allowlisted key.
    case cachedContent
    /// The bounded wait elapsed with no signal and no cached content (an empty account, or a cache that never filled).
    case settled
}
