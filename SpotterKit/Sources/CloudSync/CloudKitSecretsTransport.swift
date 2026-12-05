import CloudKit
import Foundation
import SpotterModels

/// The real secrets transport: one `SpotterSourceSecret` record per source in the DEFAULT zone of the user's
/// PRIVATE database (no custom zone, no sharing, no public database). This is the only file that names
/// `CKDatabase` or `CKRecord`.
///
/// - `sourceID` is a plain, queryable field; the secrets payload is set ONLY through `CKRecord.encryptedValues`,
///   so it is never a plain field and never queryable. The record name is the source UUID, so a source maps to
///   exactly one record.
/// - Writes are last-writer-wins by `stamp`: the server record is read first, a strictly newer one is returned as
///   `.stale`, and the write uses `.ifServerRecordUnchanged`, retrying when another device wrote in between.
/// - Remote changes: `subscribe()` registers a `CKQuerySubscription` (silent push). The app delegate forwards
///   the push by calling `notifyRemoteChange()`. Push is best-effort; callers also poll on `.active`.
///
/// No unit test touches this type (no real `CKContainer`); the owner device check covers it, including TV
/// delivery. The CloudKit schema must be deployed from Development to Production before release (record type
/// `SpotterSourceSecret`, encrypted `payload`, queryable index on `sourceID`).
public final class CloudKitSecretsTransport: SecretsTransport, @unchecked Sendable {
    public static let defaultContainerIdentifier = "iCloud.com.emeraldpi.spotter"
    public static let subscriptionID = "spotter-source-secrets"

    private enum Key {
        static let sourceID = "sourceID"
        static let configStamp = "configStamp"
        static let stamp = "stamp"
        static let deleted = "deleted"
        static let payload = "payload"
    }

    private let database: CKDatabase
    private let continuation: AsyncStream<Void>.Continuation
    public let remoteChanges: AsyncStream<Void>
    private let failureLock = NSLock()
    private var _lastFailureCode: String?

    public init(containerIdentifier: String = CloudKitSecretsTransport.defaultContainerIdentifier) {
        database = CKContainer(identifier: containerIdentifier).privateCloudDatabase
        (remoteChanges, continuation) = AsyncStream.makeStream(of: Void.self, bufferingPolicy: .bufferingNewest(1))
    }

    /// Redacted classification of the most recent failure (diagnostics only). Never an Error or message.
    public var lastFailureCode: String? { failureLock.withLock { _lastFailureCode } }

    private func noteFailure(_ error: any Error) {
        failureLock.withLock { _lastFailureCode = SyncErrorCode.name(of: error) }
    }

    /// Call when a silent push arrives for the subscription.
    public func notifyRemoteChange() {
        continuation.yield()
    }

    // MARK: SecretsTransport

    public func save(_ record: SecretRecord) async throws -> SecretSaveOutcome {
        let fields: SecretRecordFields
        do { fields = try record.fields() } catch { throw SecretsTransportError.unavailable(.other) }
        let recordID = CKRecord.ID(recordName: fields.sourceID)

        for _ in 0..<3 {
            let existing = try await serverRecord(recordID)
            switch SecretWriteGuard.decide(existing: existing.map(Self.tolerantFields(of:)), incoming: record) {
            case .alreadySaved: return .saved
            case .stale(let current): return .stale(current: current)
            case .unreadable: throw SecretsTransportError.unreadableExisting
            case .write: break
            }
            let target = existing ?? CKRecord(recordType: SecretRecord.recordType, recordID: recordID)
            Self.write(fields, into: target)
            do {
                let result = try await database.modifyRecords(
                    saving: [target], deleting: [], savePolicy: .ifServerRecordUnchanged, atomically: true)
                switch result.saveResults[recordID] {
                case .success: return .saved
                case .failure(let error):
                    if (error as? CKError)?.code == .serverRecordChanged { continue }
                    throw map(error)
                case nil: throw SecretsTransportError.unavailable(.other)
                }
            } catch let error as SecretsTransportError {
                throw error
            } catch {
                if (error as? CKError)?.code == .serverRecordChanged { continue }
                throw map(error)
            }
        }
        throw SecretsTransportError.unavailable(.other)
    }

    public func fetch(_ sourceID: SourceID) async throws -> SecretRecord? {
        guard let record = try await serverRecord(CKRecord.ID(recordName: sourceID.rawValue.uuidString)) else {
            return nil
        }
        return try? SecretRecord(fields: Self.fields(of: record))
    }

    public func fetchAll() async throws -> [SecretRecord] {
        let query = CKQuery(recordType: SecretRecord.recordType, predicate: NSPredicate(format: "%K != %@", Key.sourceID, ""))
        var records: [SecretRecord] = []
        do {
            var page = try await database.records(matching: query, resultsLimit: CKQueryOperation.maximumResults)
            while true {
                for (_, result) in page.matchResults {
                    if case .success(let ckRecord) = result,
                       let record = try? SecretRecord(fields: Self.fields(of: ckRecord)) {
                        records.append(record)
                    }
                }
                guard let cursor = page.queryCursor else { break }
                page = try await database.records(continuingMatchFrom: cursor, resultsLimit: CKQueryOperation.maximumResults)
            }
        } catch {
            throw map(error)
        }
        return records
    }

    public func subscribe() async throws {
        let subscription = CKQuerySubscription(
            recordType: SecretRecord.recordType, predicate: NSPredicate(value: true),
            subscriptionID: Self.subscriptionID,
            options: [.firesOnRecordCreation, .firesOnRecordUpdate, .firesOnRecordDeletion])
        let info = CKSubscription.NotificationInfo()
        info.shouldSendContentAvailable = true
        subscription.notificationInfo = info
        do { _ = try await database.save(subscription) } catch { throw map(error) }
    }

    // MARK: Mapping

    private func serverRecord(_ id: CKRecord.ID) async throws -> CKRecord? {
        do {
            return try await database.record(for: id)
        } catch let error as CKError where error.code == .unknownItem {
            return nil
        } catch {
            throw map(error)
        }
    }

    private static func write(_ fields: SecretRecordFields, into record: CKRecord) {
        record[Key.sourceID] = fields.sourceID as NSString
        record[Key.configStamp] = fields.configStamp as NSData
        record[Key.stamp] = fields.stamp as NSData
        record[Key.deleted] = NSNumber(value: fields.deleted)
        // The secrets: encrypted values only, never a plain field.
        record.encryptedValues[Key.payload] = fields.encryptedPayload
    }

    /// Whatever the server record holds, missing fields as empty data, so the plain stamp can be compared before
    /// anything else is decoded (a newer, undecodable record must never be overwritten by an older write).
    private static func tolerantFields(of record: CKRecord) -> SecretRecordFields {
        SecretRecordFields(
            sourceID: record[Key.sourceID] as? String ?? "", configStamp: record[Key.configStamp] as? Data ?? Data(),
            stamp: record[Key.stamp] as? Data ?? Data(),
            deleted: (record[Key.deleted] as? NSNumber)?.int64Value ?? -1,
            encryptedPayload: record.encryptedValues[Key.payload] as? Data ?? Data())
    }

    private static func fields(of record: CKRecord) throws -> SecretRecordFields {
        guard let sourceID = record[Key.sourceID] as? String,
              let configStamp = record[Key.configStamp] as? Data,
              let stamp = record[Key.stamp] as? Data,
              let deleted = (record[Key.deleted] as? NSNumber)?.int64Value,
              let payload = record.encryptedValues[Key.payload] as? Data else {
            throw SecretRecord.DecodingFailure.corrupt
        }
        return SecretRecordFields(
            sourceID: sourceID, configStamp: configStamp, stamp: stamp, deleted: deleted, encryptedPayload: payload)
    }

    private func map(_ error: any Error) -> SecretsTransportError {
        noteFailure(error)
        guard let ck = error as? CKError else { return .unavailable(.other) }
        switch ck.code {
        case .notAuthenticated, .badContainer, .missingEntitlement, .permissionFailure, .managedAccountRestricted:
            return .unavailable(.noAccount)
        case .quotaExceeded:
            return .unavailable(.quotaExceeded)
        case .networkUnavailable, .networkFailure, .serviceUnavailable, .requestRateLimited, .zoneBusy,
             .accountTemporarilyUnavailable:
            return .unavailable(.network)
        default:
            return .unavailable(.other)
        }
    }
}
