/// One ESPN feed of a schedule check, ready to draw. A failed main request and its backup are one feed. It is a plain value, so
/// a details screen pushed with it keeps showing the check that was opened while newer checks arrive.
struct ScheduleDiagnosticFeed: Identifiable, Hashable, Sendable {
    /// `recovered`: the main request failed but its backup worked.
    enum Status: Hashable, Sendable {
        case failed, recovered, ok
    }

    let id: String
    let title: String
    let status: Status
    /// The short trailing text: the game count, or what went wrong.
    let summary: String
    let gameCount: Int
    let parts: [ScheduleDiagnosticPart]
}
