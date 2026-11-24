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
            Button(title, action: action)
                .buttonStyle(.borderedProminent)
                .accessibilityAddTraits(.isSelected)
        } else {
            Button(title, action: action)
                .buttonStyle(.bordered)
        }
    }
}
