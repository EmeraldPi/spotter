import CloudKit
import Foundation
import Testing
@testable import CloudSync

/// Pins the redacted error-code names: CloudKit code names, plain NSError domains, and Swift errors.
/// None of these strings can carry user data (no messages, URLs or record contents).
struct SyncErrorCodeTests {
    @Test func cloudKitCodesReadAsNames() {
        #expect(SyncErrorCode.name(of: CKError(.notAuthenticated)) == "CKError notAuthenticated")
        #expect(SyncErrorCode.name(of: CKError(.networkFailure)) == "CKError networkFailure")
        #expect(SyncErrorCode.name(of: CKError(.permissionFailure)) == "CKError permissionFailure")
        #expect(SyncErrorCode.name(of: CKError(.missingEntitlement)) == "CKError missingEntitlement")
        #expect(SyncErrorCode.name(of: CKError(.invalidArguments)) == "CKError invalidArguments")
        #expect(SyncErrorCode.name(of: .quotaExceeded) == "quotaExceeded")
    }

    @Test func plainErrorsReadAsDomainAndCode() {
        let urlError = URLError(.notConnectedToInternet) as Error
        #expect(SyncErrorCode.name(of: urlError).contains("NSURLErrorDomain"))
        #expect(SyncErrorCode.name(of: SecretsTransportError.unavailable(.network)).contains("SecretsTransportError"))
    }

    @Test func unknownCodesFallBackToNumbers() {
        #expect(SyncErrorCode.name(of: CKError.Code(rawValue: 9999)!) == "code 9999")
    }
}
