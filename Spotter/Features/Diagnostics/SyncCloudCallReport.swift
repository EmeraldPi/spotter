import CloudSync
import Foundation

/// The redacted outcome of one secrets-transport call: a record count or a reason class plus the underlying
/// error code name, with a timestamp. Never an Error, URL, record or secret (code names carry no user data).
enum SyncCloudCallReport: Equatable, Sendable {
    case fetched(count: Int, at: Date)
    case subscribed(at: Date)
    case failed(reason: SecretsTransportError.Reason, code: String, at: Date)
}
