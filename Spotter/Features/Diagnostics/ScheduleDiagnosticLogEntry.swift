import ESPNClient
import Foundation

/// One retained live-log entry: a stable identity plus a typed, already-sanitized event. There is no free-text field.
struct ScheduleDiagnosticLogEntry: Identifiable, Equatable, Sendable {
    let id: UUID
    let event: ScheduleFetchEvent

    init(id: UUID = UUID(), event: ScheduleFetchEvent) {
        self.id = id
        self.event = event
    }

    /// Request attempts and retries exist only in verbose mode; query summaries are always kept.
    var isRequestDetail: Bool {
        switch event {
        case .attemptFinished, .retryScheduled: true
        case .queryFinished: false
        }
    }
}
