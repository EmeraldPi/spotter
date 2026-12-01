import Foundation

public struct SyncLocalStateLoad: Sendable, Equatable {
    /// `state.isEnabled` already reflects the authoritative flag.
    public let state: SyncLocalState
    public let consent: SyncConsent

    public init(state: SyncLocalState, consent: SyncConsent) {
        self.state = state
        self.consent = consent
    }
}
