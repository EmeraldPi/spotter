import SwiftUI

/// A read-only Settings row: a title with a short trailing `value` or a longer `detail` below it. It has no action, but the
/// remote stops on it and it takes the same white highlight as the button rows, so the reader always sees where they are.
struct TVSettingsInfoRow: View {
    let title: String
    var value: String?
    var detail: String?
    @FocusState private var isFocused: Bool
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.tvSettingsRowHeight) private var height

    var body: some View {
        let palette = TVSettingsPalette(colorScheme: colorScheme, reduceTransparency: reduceTransparency)
        let secondary = isFocused ? palette.focusedSecondary : palette.secondary
        HStack(spacing: height * 0.3) {
            VStack(alignment: .leading, spacing: height * 0.05) {
                Text(title)
                if let detail {
                    Text(verbatim: detail)
                        .font(.footnote)
                        .foregroundStyle(secondary)
                }
            }
            Spacer(minLength: height * 0.3)
            if let value {
                Text(verbatim: value)
                    .foregroundStyle(secondary)
                    .multilineTextAlignment(.trailing)
            }
        }
        .font(.headline.weight(.medium))
        .foregroundStyle(isFocused ? palette.focusedLabel : palette.label)
        .padding(.horizontal, height * 0.45)
        .padding(.vertical, height * 0.15)
        .frame(maxWidth: .infinity, minHeight: height, alignment: .leading)
        .background {
            // A capsule at one line; the corners stay the same when the row grows.
            RoundedRectangle(cornerRadius: height * 0.5, style: .continuous)
                .fill(isFocused ? palette.focusedRow : palette.row)
                .shadow(color: .black.opacity(isFocused ? 0.35 : 0), radius: 18, y: 10)
        }
        .accessibilityElement(children: .combine)
        .focusable()
        .focused($isFocused)
        .scaleEffect(isFocused ? 1.03 : 1)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: isFocused)
    }
}
