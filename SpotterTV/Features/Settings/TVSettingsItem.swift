import Foundation

/// The nine rows of the tvOS Settings root, in their fixed order. Each row's symbol fills the large square while the row has
/// focus and while its screen is open.
enum TVSettingsItem: String, CaseIterable, Hashable {
    case favorites, leagueOrder, hiddenLeagues, appearance, sourceRefresh, iCloud, about, diagnostics, syncDiagnostics

    var title: String {
        switch self {
        case .favorites: "Favorite Teams"
        case .leagueOrder: "League Order"
        case .hiddenLeagues: "Hidden Leagues"
        case .appearance: "Appearance"
        case .sourceRefresh: "Source Refresh"
        case .iCloud: "iCloud"
        case .about: "About"
        case .diagnostics: "Diagnostics"
        case .syncDiagnostics: "Sync Diagnostics"
        }
    }

    var symbol: String {
        switch self {
        case .favorites: "star.fill"
        case .leagueOrder: "list.number"
        case .hiddenLeagues: "eye.slash"
        case .appearance: "circle.lefthalf.filled"
        case .sourceRefresh: "arrow.clockwise"
        case .iCloud: "icloud.fill"
        case .about: "info.circle"
        case .diagnostics: "waveform.path.ecg"
        case .syncDiagnostics: "arrow.triangle.2.circlepath"
        }
    }

    /// The screen this row pushes into the column.
    var detail: TVSettingsDetail {
        switch self {
        case .favorites: .shared(.favorites)
        case .leagueOrder: .shared(.leagueOrder)
        case .hiddenLeagues: .shared(.hiddenLeagues)
        case .appearance: .appearance
        case .sourceRefresh: .sourceRefresh
        case .iCloud: .iCloud
        case .about: .shared(.about)
        case .diagnostics: .shared(.diagnostics)
        case .syncDiagnostics: .shared(.syncDiagnostics)
        }
    }
}
