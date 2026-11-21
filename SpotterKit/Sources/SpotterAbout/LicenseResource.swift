import Foundation

/// A license text bundled with the app, readable offline through ``LicenseBundle``.
public enum LicenseResource: String, CaseIterable, Sendable, Hashable, Identifiable {
    case spotter, gpl3, aetherEngine, lgpl21, dav1d, zimg, libzvbiMIT, libdovi, anime4k

    public var id: String { rawValue }

    /// Full basename of the bundled `.txt` file.
    public var filename: String {
        switch self {
        case .spotter: "Spotter-LICENSE.txt"
        case .gpl3: "GPL-3.0.txt"
        case .aetherEngine: "AetherEngine-LICENSE.txt"
        case .lgpl21: "LGPL-2.1.txt"
        case .dav1d: "dav1d.BSD-2-Clause.txt"
        case .zimg: "zimg.WTFPL.txt"
        case .libzvbiMIT: "libzvbi-ure.MIT.txt"
        case .libdovi: "LibDovi-LICENSE.txt"
        case .anime4k: "Anime4K.MIT.txt"
        }
    }

    public var title: String {
        switch self {
        case .spotter: "Spotter license (GPL-3.0 with App Store / DRM exception)"
        case .gpl3: "GNU General Public License v3"
        case .aetherEngine: "AetherEngine license (LGPL-3.0 with exception)"
        case .lgpl21: "GNU Lesser General Public License v2.1"
        case .dav1d: "dav1d license (BSD 2-Clause)"
        case .zimg: "zimg license (WTFPL)"
        case .libzvbiMIT: "libzvbi ure.c / ure.h license (MIT)"
        case .libdovi: "libdovi license (MIT) and notices"
        case .anime4k: "Anime4K license (MIT)"
        }
    }
}
