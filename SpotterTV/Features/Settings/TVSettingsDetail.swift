import SpotterAbout

/// Every screen the tvOS Settings column can push: the TV-only screens plus the shared `SettingsRoute` ones. One type
/// keeps the path readable, so the fixed left pane can show the symbol and title of whatever the column is showing.
enum TVSettingsDetail: Hashable {
    case appearance, sourceRefresh, iCloud
    /// The component and credit lists About opens.
    case components, credits
    /// The feed lists Diagnostics opens.
    case scheduleFeeds, liveScores
    case shared(SettingsRoute)

    /// The root row this screen belongs to (disclosures and licenses are reached through About).
    var item: TVSettingsItem {
        switch self {
        case .appearance: .appearance
        case .sourceRefresh: .sourceRefresh
        case .iCloud: .iCloud
        case .components, .credits: .about
        case .scheduleFeeds, .liveScores: .diagnostics
        case .shared(let route):
            switch route {
            case .favorites: .favorites
            case .hiddenLeagues: .hiddenLeagues
            case .leagueOrder: .leagueOrder
            case .about, .disclosure, .license: .about
            case .diagnostics, .diagnosticFeed, .diagnosticLog: .diagnostics
            case .syncDiagnostics: .syncDiagnostics
            }
        }
    }

    var title: String {
        switch self {
        case .components: "Open-Source Components"
        case .credits: "Development Credits"
        case .scheduleFeeds: ScheduleDiagnosticsPresentation.scheduleFeedsTitle
        case .liveScores: ScheduleDiagnosticsPresentation.liveScoresTitle
        case .shared(.diagnosticLog): ScheduleDiagnosticsPresentation.activityLogTitle
        case .shared(.diagnosticFeed(let feed)): feed.title
        case .shared(.disclosure(let id)): AboutLookup.disclosure(id: id)?.title ?? item.title
        case .shared(.license(let resource)): resource.title
        default: item.title
        }
    }
}
