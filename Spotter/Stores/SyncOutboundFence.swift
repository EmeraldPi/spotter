import CloudSync
import Foundation

/// Bridges the secrets service (an actor) to the coordinator's main-actor outbound fence. The coordinator installs
/// `check` once it is fully initialized; until then (and in unit tests with no coordinator) nothing is fenced.
final class SyncOutboundFence: @unchecked Sendable {
    @MainActor var check: (@MainActor (SecretRecord) -> Bool)?

    func allows(_ record: SecretRecord) async -> Bool {
        await MainActor.run { check?(record) ?? true }
    }
}
