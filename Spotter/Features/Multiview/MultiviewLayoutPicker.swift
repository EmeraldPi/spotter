import Playback
import SwiftUI

/// Grid/Focus toggle: two buttons in an explicitly drawn glass capsule (the system segmented style draws its own glass,
/// which cannot join the chrome's opacity animation). The selected segment gets a filled capsule highlight.
struct MultiviewLayoutPicker: View {
    @Binding var selection: MultiviewLayout

    var body: some View {
        HStack(spacing: 0) {
            segment("Grid", layout: .grid)
            segment("Focus", layout: .focus)
        }
        .padding(3)
        .glassEffect(.regular, in: .capsule)
        .fixedSize()
    }

    private func segment(_ title: LocalizedStringKey, layout: MultiviewLayout) -> some View {
        let isSelected = selection == layout
        return Button {
            selection = layout
        } label: {
            Text(title)
                .font(.subheadline.weight(isSelected ? .semibold : .regular))
                .foregroundStyle(.primary)
                .padding(.horizontal, 16)
                .padding(.vertical, 6)
                .background {
                    if isSelected { Capsule().fill(.primary.opacity(0.2)) }
                }
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
