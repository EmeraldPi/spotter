import CloudKit
import Foundation

/// Reads the signed-in iCloud account through `CKContainer.accountStatus()`, fingerprinting with the ubiquity
/// identity token when the system has one. Not covered by unit tests (it needs a real account); the owner
/// device checklist covers it.
///
/// Why CloudKit status and not just the token: on tvOS the ubiquity token can be absent while iCloud (and
/// CloudKit) is signed in and working, which wrongly gates the whole engine off. A nil token with an available
/// status reads as available with an EMPTY fingerprint: switch detection cannot distinguish two unfingerprinted
/// accounts, which is accepted on single-user TV and conservative everywhere else (any fingerprint change still
/// resets the gate).
@MainActor
public final class CloudKitAccountProbe: CloudAccountProbing {
    public init() {}

    public func current() async -> CloudAccountState {
        let status = try? await CKContainer.default().accountStatus()
        guard status == .available else { return .unavailable }
        if let token = FileManager.default.ubiquityIdentityToken,
           let archived = try? NSKeyedArchiver.archivedData(withRootObject: token, requiringSecureCoding: false) {
            return .available(fingerprint: CloudAccountState.identityDigest(ofArchivedToken: archived))
        }
        return .available(fingerprint: Data())
    }
}
