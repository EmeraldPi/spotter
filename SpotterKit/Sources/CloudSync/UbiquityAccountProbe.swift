import Foundation

/// Reads the signed-in iCloud account through `FileManager.ubiquityIdentityToken`. Not covered by unit
/// tests (it needs a real account); the owner device checklist covers it.
@MainActor
public final class UbiquityAccountProbe: CloudAccountProbing {
    public init() {}

    public func current() -> CloudAccountState {
        guard let token = FileManager.default.ubiquityIdentityToken,
              let archived = try? NSKeyedArchiver.archivedData(withRootObject: token, requiringSecureCoding: false)
        else { return .unavailable }
        return .available(fingerprint: CloudAccountState.identityDigest(ofArchivedToken: archived))
    }
}
