import Foundation

public struct SyncLocalStateLoad: Sendable, Equatable {
    /// `state.isEnabled` reflects the authoritative flag when `consent` is `.enabled` or `.disabled`. On
    /// `.held` the flag could not be read, so `isEnabled` is only the `sync.json` mirror or the default `true`:
    /// callers MUST authorize every iCloud read and write from `consent`, never from `state.isEnabled`.
    public let state: SyncLocalState
    public let consent: SyncConsent

    public init(state: SyncLocalState, consent: SyncConsent) {
        self.state = state
        self.consent = consent
    }
}
