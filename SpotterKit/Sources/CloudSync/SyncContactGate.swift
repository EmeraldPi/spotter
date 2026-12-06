/// Pure readiness decision for one contact epoch (an epoch starts at `start` and at every account switch).
///
/// Precedence: initialSync > signal > cachedContent > settled. The first non-nil result is LATCHED for the
/// epoch, so a cache that empties without an event cannot close the gate again; `reset` starts a new epoch.
struct SyncContactGate: Sendable, Equatable {
    /// `.initialSync` or `.signal`, set by notifications delivered this epoch.
    private(set) var signal: SyncContactReason?
    /// The contact wake fired for this epoch.
    var settled = false
    /// False after an account switch this process: cached bytes could predate the system's replacement.
    private(set) var cacheTrusted = true
    private(set) var latched: SyncContactReason?

    init(cacheTrusted: Bool = true) { self.cacheTrusted = cacheTrusted }

    /// Records a notification. `.initialSync` outranks `.signal`; other reasons are not signals.
    mutating func note(_ reason: SyncContactReason) {
        switch reason {
        case .initialSync: signal = .initialSync
        case .signal: signal = signal ?? .signal
        case .cachedContent, .settled: break
        }
    }

    /// The reason the gate is open for, latching the first one found.
    mutating func evaluate(cacheHasContent: Bool) -> SyncContactReason? {
        if let latched { return latched }
        let found: SyncContactReason?
        if let signal {
            found = signal
        } else if cacheHasContent, cacheTrusted {
            found = .cachedContent
        } else if settled {
            found = .settled
        } else {
            found = nil
        }
        latched = found
        return found
    }

    /// A new epoch: nothing remembered, the latch cleared.
    mutating func reset(cacheTrusted: Bool) {
        self = SyncContactGate(cacheTrusted: cacheTrusted)
    }
}
