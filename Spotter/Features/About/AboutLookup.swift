import Foundation
import SpotterAbout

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
