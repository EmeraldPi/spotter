import Foundation
import SpotterAbout

enum AppBuildInfo {
    /// "1.0 (1)", the short version alone, or "Unknown". Wrong-typed or empty metadata is ignored.
    static func versionText(info: [String: Any]) -> String {
        let version = (info["CFBundleShortVersionString"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        let build = (info["CFBundleVersion"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        guard let version else { return "Unknown" }
        guard let build else { return version }
        return "\(version) (\(build))"
    }
}

/// Catalog lookups and fixed copy shared by the About screens.
enum AboutLookup {
    static let missingDisclosureText = "Disclosure not found"
    static let licenseFailureText = "Couldn't load this bundled license."
    /// The Spotter source repository is not public yet; About shows its URL as text, not a link.
    /// Flip to `true` (one line) once https://github.com/EmeraldPi/spotter resolves.
    static let sourceRepositoryIsPublished = false

    static func disclosure(id: String) -> OpenSourceDisclosure? {
        AboutCatalog.disclosures.first { $0.id == id }
    }
}
