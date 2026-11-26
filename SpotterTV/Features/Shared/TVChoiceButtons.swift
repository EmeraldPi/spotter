import SwiftUI

/// A row of click-to-select option buttons. Moving focus never changes the selection; only a click does.
struct TVChoiceButtons<Value: Hashable>: View {
    let title: String
    let options: [Value]
    let label: (Value) -> String
    @Binding var selection: Value

    var body: some View {
        HStack(spacing: 20) {
            ForEach(options, id: \.self) { option in
                TVChoiceButton(title: label(option), isSelected: option == selection) {
                    selection = option
                }
            }
        }
        .focusSection()
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
    }
}

private struct TVChoiceButton: View {
    let title: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        if isSelected {
            // Selection is not tint alone (Differentiate Without Color): a leading checkmark marks the selected option. The glyph is
            // decorative. On tvOS 27.2 a separate `Image` child surfaced as an AX element ("Selected") even with `accessibilityHidden`,
            // and `.accessibilityElement(children: .ignore)` turned the Button into an `Other`; an inline symbol inside the one `Text`
            // keeps a real Button whose name is exactly `title`, with the selected trait carrying the state.
            Button(action: action) {
                Text("\(Image(systemName: "checkmark"))  \(title)")
                    .accessibilityLabel(title)
            }
            .buttonStyle(.borderedProminent)
            .accessibilityAddTraits(.isSelected)
        } else {
            Button(title, action: action)
                .buttonStyle(.bordered)
        }
    }
}
