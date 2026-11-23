import Testing
@testable import Spotter

@Suite struct TeamColorContrastTests {
    private static let hexes: [String?] = ["FFFFFF", "FFFF00", "FFD700", "FF0000", "00FF00", "00FFFF", "CCCCCC", "000000", "1D428A", "552583", nil, "zzzzzz", "12345"]

    @Test func whiteTextStaysReadableOnEveryTeamColor() {
        for hex in Self.hexes {
            let c = TeamColor.components(hex: hex)
            let bg = TeamColor.relativeLuminance(red: c.red, green: c.green, blue: c.blue)
            #expect(bg <= TeamColor.maximumLuminance + 1e-9, "\(hex ?? "nil")")
            // `.white.opacity(0.8)` (lowest text opacity on the cards) composited in sRGB over the stop.
            let t = (0.8 + 0.2 * c.red, 0.8 + 0.2 * c.green, 0.8 + 0.2 * c.blue)
            #expect(TeamColor.contrastRatio(TeamColor.relativeLuminance(red: t.0, green: t.1, blue: t.2), bg) >= 4.5, "\(hex ?? "nil")")
        }
    }

    @Test func clampLeavesAlreadyDarkColorsAlone() {
        let navy = TeamColor.components(hex: "1D428A")
        #expect(navy.red == 0x1D / 255.0 && navy.green == 0x42 / 255.0 && navy.blue == 0x8A / 255.0)
        let purple = TeamColor.components(hex: "552583")
        #expect(purple.red == 0x55 / 255.0 && purple.green == 0x25 / 255.0 && purple.blue == 0x83 / 255.0)
        let gray = TeamColor.components(hex: nil)
        #expect(gray.red == gray.green && gray.green == gray.blue && abs(gray.red - 0.35) < 0.01)
    }

    @Test func nearBlackLiftsOnlyToTheMinimum() {
        let black = TeamColor.components(hex: "000000")
        let l = TeamColor.relativeLuminance(red: black.red, green: black.green, blue: black.blue)
        #expect(black.red == black.green && black.green == black.blue)
        #expect(l >= TeamColor.minimumLuminance - 1e-9 && l <= TeamColor.minimumLuminance + 0.001)
    }

    @Test func everyGradientStopIsOpaqueAndReadable() {
        let stops = TeamColor.stopComponents(awayHex: "FFFFFF", homeHex: "000000")
        #expect(stops.count == 3)
        #expect(stops[1].red == 0 && stops[1].green == 0 && stops[1].blue == 0)
        for s in stops {
            let bg = TeamColor.relativeLuminance(red: s.red, green: s.green, blue: s.blue)
            let t = (0.8 + 0.2 * s.red, 0.8 + 0.2 * s.green, 0.8 + 0.2 * s.blue)
            #expect(TeamColor.contrastRatio(TeamColor.relativeLuminance(red: t.0, green: t.1, blue: t.2), bg) >= 4.5)
        }
    }

    @Test func luminanceMatchesWCAGReferencePoints() {
        #expect(TeamColor.relativeLuminance(red: 1, green: 1, blue: 1) == 1)
        #expect(TeamColor.relativeLuminance(red: 0, green: 0, blue: 0) == 0)
        #expect(abs(TeamColor.contrastRatio(1, 0) - 21) < 0.0001)
    }
}
