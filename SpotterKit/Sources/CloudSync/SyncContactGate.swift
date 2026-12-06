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
    /// Keys this epoch has seen delivered (named by a notification): a key is written blind only when its own
    /// delivery arrived, the whole account was reported (`authorizeAll`), or the wait settled.
    private(set) var authorizedKeys: Set<String> = []
    private(set) var authorizesAll = false

    init(cacheTrusted: Bool = true) { self.cacheTrusted = cacheTrusted }

    /// A full download was reported (an initial sync, or the replaced values of an account change).
    mutating func authorizeAll() { authorizesAll = true }

    mutating func authorize(keys: [String]) { authorizedKeys.formUnion(keys) }

    /// Whether a key with NO stored document and NO readable remote body may be written (seeded). Present cache
    /// bytes (trusted) or this epoch's own delivery or settle authorize it; one cached key never authorizes an
    /// absent sibling.
    func mayWrite(key: String, cached: Bool) -> Bool {
        authorizesAll || settled || authorizedKeys.contains(key) || (cached && cacheTrusted)
    }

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
