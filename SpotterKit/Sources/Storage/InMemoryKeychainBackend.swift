import Foundation
import Security

/// A Keychain stand-in for unit tests, previews and the demo (no real Keychain is touched). It interprets the
/// same dictionaries `KeychainQuery` builds, with the Keychain semantics that matter here:
/// - the synchronizable attribute is part of an item's identity; a query without it matches device-only items,
///   `kSecAttrSynchronizableAny` matches both;
/// - a synchronizable item cannot use a `ThisDeviceOnly` accessibility class (`errSecParam`);
/// - adding an existing identity is `errSecDuplicateItem`; an unmatched update or delete is `errSecItemNotFound`.
/// It records every call and can inject failures.
public final class InMemoryKeychainBackend: KeychainItemBackend, @unchecked Sendable {
    public struct Item: Equatable, Sendable {
        public let service: String
        public let account: String
        public let synchronizable: Bool
        public var data: Data
        public var accessible: String
    }

    public enum Operation: Equatable, Sendable { case copy, add, update, delete }
    public enum Match: Equatable, Sendable { case any, deviceOnly, synchronizable }

    public struct Call: Equatable, Sendable {
        public let operation: Operation
        /// `nil` for a listing (no account in the query).
        public let account: String?
        public let match: Match
    }

    private struct Failure {
        var operation: Operation
        var account: String?
        var match: Match?
        var listingOnly: Bool
        var status: OSStatus
        var skip: Int
        var remaining: Int
    }

    private let lock = NSLock()
    private var stored: [Item] = []
    private var recorded: [Call] = []
    private var failures: [Failure] = []
    private let defaultSeedService: String

    public init(defaultSeedService: String = KeychainSecretStore.defaultService) {
        self.defaultSeedService = defaultSeedService
    }

    // MARK: Test inspection and setup

    public var items: [Item] {
        lock.withLock { stored.sorted { ($0.service, $0.account, $0.synchronizable ? 1 : 0) < ($1.service, $1.account, $1.synchronizable ? 1 : 0) } }
    }

    public var calls: [Call] { lock.withLock { recorded } }

    public func resetCalls() { lock.withLock { recorded = [] } }

    public func seed(service: String? = nil, account: String, data: Data, synchronizable: Bool) {
        let service = service ?? defaultSeedService
        lock.withLock {
            stored.removeAll { $0.service == service && $0.account == account && $0.synchronizable == synchronizable }
            stored.append(Item(
                service: service, account: account, synchronizable: synchronizable, data: data,
                accessible: Self.accessibleName(synchronizable: synchronizable)))
        }
    }

    /// Fails matching calls with `status`, after letting `skip` of them through, `times` times.
    public func fail(
        _ operation: Operation, account: String? = nil, match: Match? = nil, status: OSStatus, skip: Int = 0,
        times: Int = 1
    ) {
        lock.withLock {
            failures.append(Failure(
                operation: operation, account: account, match: match, listingOnly: false, status: status,
                skip: skip, remaining: times))
        }
    }

    /// Fails every listing (a copy without an account).
    public func failListing(status: OSStatus) {
        lock.withLock {
            failures.append(Failure(
                operation: .copy, account: nil, match: nil, listingOnly: true, status: status, skip: 0,
                remaining: Int.max))
        }
    }

    // MARK: KeychainItemBackend

    public func copy(_ query: [String: Any]) -> (status: OSStatus, rows: [KeychainRow]) {
        lock.withLock {
            let q = Parsed(query)
            record(.copy, q)
            if let status = injected(.copy, q) { return (status, []) }
            let matches = matching(q).sorted { ($0.account, $0.synchronizable ? 1 : 0) < ($1.account, $1.synchronizable ? 1 : 0) }
            guard !matches.isEmpty else { return (errSecItemNotFound, []) }
            let limited = q.limitAll ? matches : [matches[0]]
            return (errSecSuccess, limited.map {
                KeychainRow(service: $0.service, account: $0.account, synchronizable: $0.synchronizable, data: $0.data)
            })
        }
    }

    public func add(_ attributes: [String: Any]) -> OSStatus {
        lock.withLock {
            let q = Parsed(attributes)
            record(.add, q)
            if let status = injected(.add, q) { return status }
            guard let account = q.account, let data = attributes[kSecValueData as String] as? Data,
                  q.match != .any else { return errSecParam }
            let synchronizable = q.match == .synchronizable
            let accessible = attributes[kSecAttrAccessible as String] as? String
                ?? Self.accessibleName(synchronizable: synchronizable)
            if synchronizable && Self.isDeviceOnlyClass(accessible) { return errSecParam }
            if stored.contains(where: { $0.service == q.service && $0.account == account && $0.synchronizable == synchronizable }) {
                return errSecDuplicateItem
            }
            stored.append(Item(
                service: q.service, account: account, synchronizable: synchronizable, data: data, accessible: accessible))
            return errSecSuccess
        }
    }

    public func update(_ query: [String: Any], with attributes: [String: Any]) -> OSStatus {
        lock.withLock {
            let q = Parsed(query)
            record(.update, q)
            if let status = injected(.update, q) { return status }
            let indices = stored.indices.filter { Self.matches(stored[$0], q) }
            guard !indices.isEmpty else { return errSecItemNotFound }
            for index in indices {
                if let accessible = attributes[kSecAttrAccessible as String] as? String {
                    if stored[index].synchronizable && Self.isDeviceOnlyClass(accessible) { return errSecParam }
                    stored[index].accessible = accessible
                }
                if let data = attributes[kSecValueData as String] as? Data { stored[index].data = data }
            }
            return errSecSuccess
        }
    }

    public func delete(_ query: [String: Any]) -> OSStatus {
        lock.withLock {
            let q = Parsed(query)
            record(.delete, q)
            if let status = injected(.delete, q) { return status }
            let before = stored.count
            stored.removeAll { Self.matches($0, q) }
            return stored.count == before ? errSecItemNotFound : errSecSuccess
        }
    }

    // MARK: Internals

    private struct Parsed {
        var service: String
        var account: String?
        var match: Match
        var limitAll: Bool

        init(_ query: [String: Any]) {
            service = query[kSecAttrService as String] as? String ?? ""
            account = query[kSecAttrAccount as String] as? String
            limitAll = (query[kSecMatchLimit as String] as? String) == (kSecMatchLimitAll as String)
            if let any = query[kSecAttrSynchronizable as String] as? String, any == kSecAttrSynchronizableAny as String {
                match = .any
            } else if let flag = query[kSecAttrSynchronizable as String] as? Bool {
                match = flag ? .synchronizable : .deviceOnly
            } else {
                match = .deviceOnly  // Keychain default: a query without the attribute sees device-only items
            }
        }
    }

    private static func matches(_ item: Item, _ q: Parsed) -> Bool {
        guard item.service == q.service else { return false }
        if let account = q.account, item.account != account { return false }
        switch q.match {
        case .any: return true
        case .deviceOnly: return !item.synchronizable
        case .synchronizable: return item.synchronizable
        }
    }

    private func matching(_ q: Parsed) -> [Item] { stored.filter { Self.matches($0, q) } }

    private func record(_ operation: Operation, _ q: Parsed) {
        recorded.append(Call(operation: operation, account: q.account, match: q.match))
    }

    private func injected(_ operation: Operation, _ q: Parsed) -> OSStatus? {
        for index in failures.indices {
            let f = failures[index]
            guard f.operation == operation, f.remaining > 0 else { continue }
            if f.listingOnly { guard q.account == nil else { continue } }
            if let account = f.account, account != q.account { continue }
            if let match = f.match, match != q.match { continue }
            if failures[index].skip > 0 {
                failures[index].skip -= 1
                continue
            }
            failures[index].remaining -= 1
            return f.status
        }
        return nil
    }

    private static func accessibleName(synchronizable: Bool) -> String {
        (synchronizable ? kSecAttrAccessibleAfterFirstUnlock : kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly) as String
    }

    private static func isDeviceOnlyClass(_ accessible: String) -> Bool {
        accessible.hasSuffix("ThisDeviceOnly") || accessible == kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly as String
            || accessible == kSecAttrAccessibleWhenUnlockedThisDeviceOnly as String
            || accessible == kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly as String
    }
}
