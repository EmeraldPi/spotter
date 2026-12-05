import Foundation

/// One section of the Sync diagnostics screen: a title, its rows and an optional footer.
struct SyncDiagnosticsSection: Identifiable, Equatable {
    let id = UUID()
    var title: String
    var rows: [SyncDiagnosticsRow]
    var footer: String?
}
