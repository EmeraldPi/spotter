import CloudKit
import Foundation

/// Redacted error classification for diagnostics: error domains and code names only, never messages (which can
/// carry record contents, URLs or server names) and never an Error itself.
public enum SyncErrorCode {
    public static func name(of error: any Error) -> String {
        if let ck = error as? CKError { return "CKError " + name(of: ck.code) }
        let ns = error as NSError
        return "\(ns.domain) (\(ns.code))"
    }

    public static func name(of code: CKError.Code) -> String {
        if code == .internalError { return "internalError" }
        if code == .partialFailure { return "partialFailure" }
        if code == .networkUnavailable { return "networkUnavailable" }
        if code == .networkFailure { return "networkFailure" }
        if code == .badContainer { return "badContainer" }
        if code == .serviceUnavailable { return "serviceUnavailable" }
        if code == .requestRateLimited { return "requestRateLimited" }
        if code == .missingEntitlement { return "missingEntitlement" }
        if code == .notAuthenticated { return "notAuthenticated" }
        if code == .permissionFailure { return "permissionFailure" }
        if code == .unknownItem { return "unknownItem" }
        if code == .invalidArguments { return "invalidArguments" }
        if code == .serverRecordChanged { return "serverRecordChanged" }
        if code == .serverRejectedRequest { return "serverRejectedRequest" }
        if code == .assetFileNotFound { return "assetFileNotFound" }
        if code == .assetFileModified { return "assetFileModified" }
        if code == .incompatibleVersion { return "incompatibleVersion" }
        if code == .constraintViolation { return "constraintViolation" }
        if code == .operationCancelled { return "operationCancelled" }
        if code == .changeTokenExpired { return "changeTokenExpired" }
        if code == .batchRequestFailed { return "batchRequestFailed" }
        if code == .zoneBusy { return "zoneBusy" }
        if code == .badDatabase { return "badDatabase" }
        if code == .quotaExceeded { return "quotaExceeded" }
        if code == .managedAccountRestricted { return "managedAccountRestricted" }
        if code == .userDeletedZone { return "userDeletedZone" }
        if code == .accountTemporarilyUnavailable { return "accountTemporarilyUnavailable" }
        if code == .participantMayNeedVerification { return "participantMayNeedVerification" }
        return "code \(code.rawValue)"
    }
}
