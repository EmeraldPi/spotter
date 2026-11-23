import Foundation
import SpotterModels
import SwiftUI
import Testing
@testable import Spotter

@Suite struct TeamLogoAppearanceTests {
    private static let light = URL(string: "https://logos.example.invalid/light.png")!
    private static let dark = URL(string: "https://logos.example.invalid/dark.png")!

    private static func competitor(logo: URL?, dark: URL?) -> Competitor {
        Competitor(
            key: TeamKey(leagueID: "x", teamID: "1"), displayName: "Team", shortName: "T", abbreviation: "TTT",
            location: nil, colorHex: nil, alternateColorHex: nil, logoURL: logo, logoDarkURL: dark, score: nil,
            isHome: true)
    }

    @Test func lightPrefersStandardThenDark() {
        #expect(TeamLogoView.logoURL(for: Self.competitor(logo: Self.light, dark: Self.dark), colorScheme: .light) == Self.light)
        #expect(TeamLogoView.logoURL(for: Self.competitor(logo: nil, dark: Self.dark), colorScheme: .light) == Self.dark)
    }

    @Test func darkPrefersDarkThenStandard() {
        #expect(TeamLogoView.logoURL(for: Self.competitor(logo: Self.light, dark: Self.dark), colorScheme: .dark) == Self.dark)
        #expect(TeamLogoView.logoURL(for: Self.competitor(logo: Self.light, dark: nil), colorScheme: .dark) == Self.light)
    }

    @Test func missingVariantsGiveNil() {
        #expect(TeamLogoView.logoURL(for: Self.competitor(logo: nil, dark: nil), colorScheme: .light) == nil)
        #expect(TeamLogoView.logoURL(for: Self.competitor(logo: nil, dark: nil), colorScheme: .dark) == nil)
    }

    @Test func logoScaleIsCapped() {
        #expect(TeamLogoView.side(size: 52, scale: 1) == 52)
        #expect(TeamLogoView.side(size: 72, scale: 1.2) == 72 * 1.2)
        #expect(TeamLogoView.side(size: 72, scale: 2.35) == 72 * 1.35)
        #expect(TeamLogoView.side(size: 52, scale: 2.35) == 52 * 1.35)
    }
}
