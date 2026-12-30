/// One query of a feed: its main request or its backup, with every known fact.
struct ScheduleDiagnosticPart: Hashable, Sendable {
    let title: String
    let facts: [ScheduleDiagnosticFact]
}
