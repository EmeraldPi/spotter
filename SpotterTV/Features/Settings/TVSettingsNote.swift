import SwiftUI

/// A subdued text block (a footnote under Settings rows, a notice or a license paragraph) that the remote can still reach (plain text is not a focus stop), so a long status
/// can be read and scrolled to. Focus only brightens it; it has no action.
struct TVSettingsNote: View {
    let text: String
    var font = Font.callout
    @FocusState private var isFocused: Bool
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.tvSettingsRowHeight) private var height

    var body: some View {
        let palette = TVSettingsPalette(colorScheme: colorScheme, reduceTransparency: reduceTransparency)
        Text(text)
            .font(font)
            .foregroundStyle(isFocused ? palette.focusedLabel : palette.secondary)
            .padding(.horizontal, height * 0.45)
            .padding(.vertical, height * 0.25)
            // Full width so Down from a trailing button reaches it (a narrow row is skipped geometrically).
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: height * 0.4, style: .continuous).fill(isFocused ? palette.focusedRow : .clear))
            .focusable()
            .focused($isFocused)
    }
}
