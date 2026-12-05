import Foundation

/// One row of the Sync diagnostics screen: a fixed caption plus a value line. No secret, record, URL or Error
/// ever reaches a row.
struct SyncDiagnosticsRow: Identifiable, Equatable {
    let id = UUID()
    var title: String
    var detail: String
}
