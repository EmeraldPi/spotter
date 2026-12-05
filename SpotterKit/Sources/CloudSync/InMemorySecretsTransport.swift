import Foundation
import SpotterModels

/// One simulated device's view of an `InMemorySecretsCloud`, with injectable account conditions and call
/// counters. Never touches CloudKit.
public final class InMemorySecretsTransport: SecretsTransport, @unchecked Sendable {
    public enum Condition: Sendable, Equatable {
        case available
        case noAccount
        case offline
        /// Writes fail; reads still work.
        case quotaExceeded
    }

    private let cloud: InMemorySecretsCloud
    private let identity = UUID()
    private let lock = NSLock()
    private var condition = Condition.available
    private var saves = 0
    private var other = 0
    private var subscribes = 0
    private var delivered = 0
    private var _lastFailureCode: String?
    private let continuation: AsyncStream<Void>.Continuation
    public let remoteChanges: AsyncStream<Void>

    public init(cloud: InMemorySecretsCloud) {
        self.cloud = cloud
        (remoteChanges, continuation) = AsyncStream.makeStream(of: Void.self)
    }

    public func setCondition(_ condition: Condition) { lock.withLock { self.condition = condition } }

    public var saveCount: Int { lock.withLock { saves } }
    public var subscribeCount: Int { lock.withLock { subscribes } }
    /// Redacted classification of the most recent failure (diagnostics only). Never an Error or message.
    public var lastFailureCode: String? { lock.withLock { _lastFailureCode } }
    private func noteFailure(_ error: any Error) { lock.withLock { _lastFailureCode = SyncErrorCode.name(of: error) } }
    /// Every call of any kind, including ones that failed with `.unavailable`.
    public var totalCalls: Int { lock.withLock { saves + other + subscribes } }
    /// Remote change signals delivered to this device (it never receives signals for its own writes).
    public var deliveredSignals: Int { lock.withLock { delivered } }

    public func save(_ record: SecretRecord) async throws -> SecretSaveOutcome {
        let state = lock.withLock { () -> Condition in saves += 1; return condition }
        do {
            try Self.check(state, isWrite: true)
        } catch {
            noteFailure(error)
            throw error
        }
        return try cloud.save(record, from: identity)
    }

    public func fetch(_ sourceID: SourceID) async throws -> SecretRecord? {
        try read { cloud.record(for: sourceID) }
    }

    public func fetchAll() async throws -> [SecretRecord] {
        try read { cloud.allRecords() }
    }

    public func subscribe() async throws {
        let state = lock.withLock { () -> Condition in subscribes += 1; return condition }
        do {
            try Self.check(state, isWrite: false)
        } catch {
            noteFailure(error)
            throw error
        }
        cloud.addListener(identity) { [weak self] in self?.deliver() }
    }

    private func read<T>(_ body: () -> T) throws -> T {
        let state = lock.withLock { () -> Condition in other += 1; return condition }
        do {
            try Self.check(state, isWrite: false)
        } catch {
            noteFailure(error)
            throw error
        }
        return body()
    }

    private func deliver() {
        lock.withLock { delivered += 1 }
        continuation.yield()
    }

    private static func check(_ condition: Condition, isWrite: Bool) throws {
        switch condition {
        case .available: return
        case .noAccount: throw SecretsTransportError.unavailable(.noAccount)
        case .offline: throw SecretsTransportError.unavailable(.network)
        case .quotaExceeded: if isWrite { throw SecretsTransportError.unavailable(.quotaExceeded) }
        }
    }
}
