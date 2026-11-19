import SpotterModels
import SwiftUI

/// Converts ESPN hex colors (no `#`) into colors that stay legible on a dark background.
enum TeamColor {
    static let fallback = Color(white: 0.35)
    private static let minimumLuminance = 0.22

    static func color(hex: String?) -> Color {
        guard let hex, hex.count == 6, let value = UInt32(hex, radix: 16) else { return fallback }
        let red = Double((value >> 16) & 0xFF) / 255
        let green = Double((value >> 8) & 0xFF) / 255
        let blue = Double(value & 0xFF) / 255
        let luminance = 0.2126 * red + 0.7152 * green + 0.0722 * blue
        guard luminance < minimumLuminance else { return Color(red: red, green: green, blue: blue) }
        // Mix toward white until the color is visible against black.
        let mix = min(0.6, (minimumLuminance - luminance) * 2.5 + 0.1)
        return Color(
            red: red + (1 - red) * mix,
            green: green + (1 - green) * mix,
            blue: blue + (1 - blue) * mix)
    }

    static func gradient(for game: Game) -> LinearGradient {
        LinearGradient(
            colors: [color(hex: game.away.colorHex).opacity(0.85), Color.black.opacity(0.9), color(hex: game.home.colorHex).opacity(0.85)],
            startPoint: .leading, endPoint: .trailing)
    }
}
