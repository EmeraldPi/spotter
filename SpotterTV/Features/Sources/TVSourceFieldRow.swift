import SwiftUI

/// One line of the source editor: the label in a fixed leading column, the control beside it. The label is visual only;
/// every control carries its own accessibility label.
struct TVSourceFieldRow<Content: View>: View {
    let label: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        HStack(spacing: 40) {
            Text(label)
                .font(.headline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.trailing)
                .frame(width: 260, alignment: .trailing)
                .accessibilityHidden(true)
            content()
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .focusSection()
    }
}
