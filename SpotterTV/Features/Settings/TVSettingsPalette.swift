import SwiftUI

/// The restrained Settings colors for the current appearance. Drawn over the system backdrop. Dark: translucent charcoal rows
/// and white labels. Light: pale greys with dark labels. Reduce Transparency makes every fill opaque. Only the
/// focused row turns bright white with dark text, in both appearances.
struct TVSettingsPalette {
    let colorScheme: ColorScheme
    let reduceTransparency: Bool

    private var isDark: Bool { colorScheme == .dark }
    private func fill(_ color: Color, _ opacity: Double) -> Color { reduceTransparency ? color : color.opacity(opacity) }

    var title: Color { isDark ? Color(white: 0.78) : Color(white: 0.28) }
    var square: Color { isDark ? fill(Color(white: 0.70), 0.55) : fill(Color(white: 0.99), 0.75) }
    var symbol: Color { isDark ? Color(white: 0.13) : Color(white: 0.22) }
    var row: Color { isDark ? fill(Color(white: 0.24), 0.62) : fill(Color(white: 0.55), 0.18) }
    var label: Color { isDark ? .white : Color(white: 0.10) }
    var secondary: Color { isDark ? Color(white: 0.68) : Color(white: 0.38) }
    let focusedRow = Color.white
    let focusedLabel = Color(white: 0.08)
    let focusedSecondary = Color(white: 0.40)
}
