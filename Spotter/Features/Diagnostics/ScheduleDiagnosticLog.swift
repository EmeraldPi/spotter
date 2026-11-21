import ESPNClient
import Foundation

/// A fixed-capacity ring of typed events: O(1) append that overwrites the oldest slot, newest-first reads.
/// Memory only; not Codable.
struct ScheduleDiagnosticLog {
    let capacity: Int
    private var slots: [ScheduleDiagnosticLogEntry?]
    /// Next slot to write.
    private var head = 0
    private(set) var count = 0

    init(capacity: Int) {
        precondition(capacity > 0)
        self.capacity = capacity
        slots = Array(repeating: nil, count: capacity)
    }

    @discardableResult
    mutating func append(_ event: ScheduleFetchEvent) -> ScheduleDiagnosticLogEntry {
        let entry = ScheduleDiagnosticLogEntry(event: event)
        slots[head] = entry
        head = (head + 1) % capacity
        count = min(count + 1, capacity)
        return entry
    }

    /// At most `capacity` entries, newest first.
    var entriesNewestFirst: [ScheduleDiagnosticLogEntry] {
        (0..<count).compactMap { slots[(head - 1 - $0 + 2 * capacity) % capacity] }
    }

    /// Drops attempt/retry entries (≤ capacity of them), keeping summaries in their original order and identity.
    mutating func removeRequestDetails() {
        let kept = entriesNewestFirst.reversed().filter { !$0.isRequestDetail }
        slots = Array(repeating: nil, count: capacity)
        head = 0
        count = 0
        for entry in kept {
            slots[head] = entry
            head = (head + 1) % capacity
            count += 1
        }
        head %= capacity
    }
}
