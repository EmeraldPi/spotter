import CloudSync
import Foundation

/// The redacted outcome of one secrets-transport call: a record count or a reason class with a timestamp.
/// Never an Error, URL, record or secret.
enum SyncCloudCallReport: Equatable, Sendable {
    case fetched(count: Int, at: Date)
    case subscribed(at: Date)
    case failed(reason: SecretsTransportError.Reason, at: Date)
}
