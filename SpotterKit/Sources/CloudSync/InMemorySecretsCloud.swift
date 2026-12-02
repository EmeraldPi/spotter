import Foundation
import SpotterModels

/// A shared in-memory "cloud" for tests, previews and the demo: several `InMemorySecretsTransport`s (one per
/// simulated device) read and write it. It stores the WIRE form (`SecretRecordFields`), so everything that goes
/// through it exercises the record schema, and it exposes the plain and encrypted bytes separately.
public final class InMemorySecretsCloud: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: [String: SecretRecordFields] = [:]
    private var listeners: [UUID: @Sendable () -> Void] = [:]

    public init() {}

    /// Conditional last-writer-wins write. Notifies every listener except the writer.
    func save(_ record: SecretRecord, from writer: UUID) throws -> SecretSaveOutcome {
        let fields = try record.fields()
        let notify: [@Sendable () -> Void]
        do {
            lock.lock()
            defer { lock.unlock() }
            if let existing = stored[fields.sourceID], let current = try? SecretRecord(fields: existing) {
                if current.stamp > record.stamp { return .stale(current: current) }
                if current.stamp == record.stamp { return .saved }
            }
            stored[fields.sourceID] = fields
            notify = listeners.filter { $0.key != writer }.map(\.value)
        }
        notify.forEach { $0() }
        return .saved
    }

    func record(for id: SourceID) -> SecretRecord? {
        lock.withLock { stored[id.rawValue.uuidString] }.flatMap { try? SecretRecord(fields: $0) }
    }

    func allRecords() -> [SecretRecord] {
        lock.withLock { stored.values.sorted { $0.sourceID < $1.sourceID } }.compactMap { try? SecretRecord(fields: $0) }
    }

    func addListener(_ id: UUID, _ listener: @escaping @Sendable () -> Void) {
        lock.withLock { listeners[id] = listener }
    }

    /// The stored wire records, ordered by source ID (test inspection).
    public func wireRecords() -> [SecretRecordFields] {
        lock.withLock { stored.values.sorted { $0.sourceID < $1.sourceID } }
    }
}
