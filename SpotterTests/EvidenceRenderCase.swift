import CoreGraphics

/// The flagless views rendered as evidence. Raw value = PNG file name.
enum EvidenceRenderCase: String, CaseIterable, Sendable {
    case nilLogoCardsLight = "nil-logo-cards-light"
    case nilLogoCardsDark = "nil-logo-cards-dark"
    case nilLogoCardsAX3Dark = "nil-logo-cards-ax3-dark"
    case gameHeaderNilLogoLight = "game-header-nil-logo-light"
    case gameHeaderNilLogoDark = "game-header-nil-logo-dark"
    case searchTeamFallbackLight = "search-team-fallback-light"
    case searchTeamFallbackDark = "search-team-fallback-dark"
    case gamesCouldntLoadLight = "games-couldnt-load-light"
    case gamesCouldntLoadDark = "games-couldnt-load-dark"
    case gamesCouldntLoadAX3Light = "games-couldnt-load-ax3-light"
    case ghostBeforeCutoffAX3Light = "ghost-before-cutoff-ax3-light"
    case ghostAtCutoffAX3Dark = "ghost-at-cutoff-ax3-dark"
    case ghostMMAAX3Light = "ghost-mma-ax3-light"
    case diagnosticsRecoveredAX3Light = "diagnostics-recovered-ax3-light"
    case diagnosticsEmptyAX3Dark = "diagnostics-empty-ax3-dark"
    case diagnosticsBothFailedAX3Light = "diagnostics-both-failed-ax3-light"
    case diagnosticsBothFailedAX3Dark = "diagnostics-both-failed-ax3-dark"
    case gamesLandscapeDark = "games-landscape-dark"
    case diagnosticsLandscapeDark = "diagnostics-landscape-dark"
    case multiviewLandscapeLight = "multiview-landscape-light"

    var options: EvidenceRenderer.Options {
        var options = EvidenceRenderer.Options()
        options.style = rawValue.hasSuffix("-dark") ? .dark : .light
        if rawValue.contains("-ax3-") { options.contentSize = .accessibilityExtraLarge }
        switch self {
        case .gamesLandscapeDark, .diagnosticsLandscapeDark, .multiviewLandscapeLight:
            options.size = CGSize(width: 874, height: 402)
            options.verticalSizeClass = .compact
        case .gameHeaderNilLogoLight, .gameHeaderNilLogoDark: options.size = CGSize(width: 402, height: 420)
        case .searchTeamFallbackLight, .searchTeamFallbackDark: options.size = CGSize(width: 402, height: 200)
        case .diagnosticsRecoveredAX3Light, .diagnosticsEmptyAX3Dark, .diagnosticsBothFailedAX3Light,
            .diagnosticsBothFailedAX3Dark:
            options.size = CGSize(width: 402, height: 1800)
        default: break
        }
        return options
    }
}
