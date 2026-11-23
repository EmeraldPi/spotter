import SpotterModels
import SwiftUI

/// Keeps ESPN hex colors inside one WCAG relative-luminance window so white text stays readable on them.
enum TeamColor {
    typealias RGB = (red: Double, green: Double, blue: Double)

    static let fallback = Color(white: 0.35)
    static let minimumLuminance = 0.03
    static let maximumLuminance = 0.10
    private static let fallbackComponents: RGB = (0.35, 0.35, 0.35)

    static func color(hex: String?) -> Color {
        let c = components(hex: hex)
        return Color(red: c.red, green: c.green, blue: c.blue)
    }

    static func components(hex: String?) -> RGB {
        guard let hex, hex.count == 6, let value = UInt32(hex, radix: 16) else { return clamp(fallbackComponents) }
        return clamp((
            Double((value >> 16) & 0xFF) / 255,
            Double((value >> 8) & 0xFF) / 255,
            Double(value & 0xFF) / 255))
    }

    private static func clamp(_ c: RGB) -> RGB {
        let luminance = relativeLuminance(red: c.red, green: c.green, blue: c.blue)
        if luminance < minimumLuminance {
            // Smallest mix toward white that reaches the minimum.
            var low = 0.0, high = 1.0
            for _ in 0..<32 {
                let mid = (low + high) / 2
                if lum(mixed: c, mid) >= minimumLuminance { high = mid } else { low = mid }
            }
            return mixed(c, high)
        }
        if luminance > maximumLuminance {
            // Largest scale toward black that stays at or below the maximum.
            var low = 0.0, high = 1.0
            for _ in 0..<32 {
                let mid = (low + high) / 2
                if lum(scaled: c, mid) <= maximumLuminance { low = mid } else { high = mid }
            }
            return (c.red * low, c.green * low, c.blue * low)
        }
        return c
    }

    private static func mixed(_ c: RGB, _ m: Double) -> RGB {
        (c.red + (1 - c.red) * m, c.green + (1 - c.green) * m, c.blue + (1 - c.blue) * m)
    }

    private static func lum(mixed c: RGB, _ m: Double) -> Double {
        let r = mixed(c, m)
        return relativeLuminance(red: r.red, green: r.green, blue: r.blue)
    }

    private static func lum(scaled c: RGB, _ k: Double) -> Double {
        relativeLuminance(red: c.red * k, green: c.green * k, blue: c.blue * k)
    }

    static func relativeLuminance(red: Double, green: Double, blue: Double) -> Double {
        func linear(_ c: Double) -> Double { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }

    static func contrastRatio(_ a: Double, _ b: Double) -> Double {
        (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }

    /// The three opaque gradient stops: away, black, home.
    static func stopComponents(awayHex: String?, homeHex: String?) -> [RGB] {
        [components(hex: awayHex), (0, 0, 0), components(hex: homeHex)]
    }

    static func gradient(for game: Game) -> LinearGradient {
        LinearGradient(
            colors: stopComponents(awayHex: game.away.colorHex, homeHex: game.home.colorHex)
                .map { Color(red: $0.red, green: $0.green, blue: $0.blue) },
            startPoint: .leading, endPoint: .trailing)
    }
}
