import Foundation
import SpotterAbout

/// Typed destinations pushed inside Settings' single navigation stack.
enum SettingsRoute: Hashable {
    case favorites
    case hiddenLeagues
    case leagueOrder
    case about
    case diagnostics
    case diagnosticFeed(ScheduleDiagnosticFeed)
    case diagnosticLog
    case syncDiagnostics
    case disclosure(id: String)
    case license(resource: LicenseResource)
}
