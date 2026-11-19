import Foundation

/// Non-persistent store for tests and previews.
public actor InMemorySecretStore: SecretStore {
    private var items: [String: Data] = [:]

    public init() {}

    public func data(for account: String) throws -> Data? {
        items[account]
    }

    public func setData(_ data: Data?, for account: String) throws {
        items[account] = data
    }

    public func storeIfAbsent(_ data: Data, for account: String) throws -> Data {
        if let existing = items[account] { return existing }
        items[account] = data
        return data
    }
}
