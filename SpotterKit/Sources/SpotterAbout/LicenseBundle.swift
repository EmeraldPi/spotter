import Foundation

/// Reads bundled license texts. Offline only: never touches the network or a source checkout.
public enum LicenseBundle {
    @concurrent
    public static func text(for resource: LicenseResource) async throws -> String {
        let name = resource.filename as NSString
        guard let url = Bundle.module.url(
            forResource: name.deletingPathExtension, withExtension: name.pathExtension)
        else { throw LicenseBundleError.missingResource }
        guard let data = try? Data(contentsOf: url),
              let text = String(data: data, encoding: .utf8), !text.isEmpty
        else { throw LicenseBundleError.unreadableResource }
        return text
    }
}
