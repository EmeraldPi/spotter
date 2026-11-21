import Foundation

/// One query line of the last schedule check, ready to draw.
struct ScheduleDiagnosticRow: Identifiable, Equatable {
    /// Position of the query in the report.
    let id: Int
    let title: String
    let details: [String]
}
