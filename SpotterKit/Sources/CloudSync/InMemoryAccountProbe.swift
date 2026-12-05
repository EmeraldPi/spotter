import Foundation

/// A settable `CloudAccountProbing` for tests and the demo.
@MainActor
public final class InMemoryAccountProbe: CloudAccountProbing {
    public var state: CloudAccountState

    public init(_ state: CloudAccountState) {
        self.state = state
    }

    public func current() async -> CloudAccountState { state }
}
