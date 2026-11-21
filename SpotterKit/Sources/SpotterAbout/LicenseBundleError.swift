/// Failure reading a bundled license text. Carries no paths or underlying errors.
public enum LicenseBundleError: Error, Sendable {
    case missingResource
    case unreadableResource
}
