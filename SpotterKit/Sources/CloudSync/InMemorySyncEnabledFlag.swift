import Foundation

/// A `SyncEnabledFlagStoring` for tests and the demo, with injectable failures.
public actor InMemorySyncEnabledFlag: SyncEnabledFlagStoring {
    public enum Failure: Error, Equatable, Sendable {
        case unreadable
        case unwritable
    }

    public private(set) var value: Bool?
    private var readFails = false
    private var writeFails = false

    public init(value: Bool? = nil) {
        self.value = value
    }

    public func setReadFails(_ fails: Bool) { readFails = fails }
    public func setWriteFails(_ fails: Bool) { writeFails = fails }

    public func read() async throws -> Bool? {
        if readFails { throw Failure.unreadable }
        return value
    }

    public func write(_ enabled: Bool) async throws {
        if writeFails { throw Failure.unwritable }
        value = enabled
    }
}
