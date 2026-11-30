import Playback
import SwiftUI

/// Grid/Focus toggle drawn entirely by us: glass capsule track, a sliding selected-segment thumb and the labels, in one
/// container. The system segmented style cannot join the chrome's opacity animation (its glass pops in on reveal), so
/// every pixel here sits under the single `.opacity` the toolbar item applies.
struct MultiviewLayoutPicker: View {
    @Binding var selection: MultiviewLayout
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var thumbSpace
    @ScaledMetric(relativeTo: .subheadline) private var segmentMinWidth: CGFloat = 90
    @ScaledMetric(relativeTo: .subheadline) private var segmentHeight: CGFloat = MultiviewChromePolicy.toolbarPillBaseHeight

    var body: some View {
        HStack(spacing: 0) {
            MultiviewLayoutSegment(
                title: "Grid", isSelected: selection == .grid, minWidth: segmentMinWidth, height: segmentHeight,
                thumbSpace: thumbSpace
            ) { select(.grid) }
            MultiviewLayoutSegment(
                title: "Focus", isSelected: selection == .focus, minWidth: segmentMinWidth, height: segmentHeight,
                thumbSpace: thumbSpace
            ) { select(.focus) }
        }
        .glassEffect(.regular, in: .capsule)
        // The thumb slides on its own short animation (never the chrome clock); instant under Reduce Motion.
        .animation(reduceMotion ? nil : .snappy(duration: 0.22), value: selection)
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Layout")
        .accessibilityValue(selection == .grid ? "Grid" : "Focus")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: select(.focus)
            case .decrement: select(.grid)
            @unknown default: break
            }
        }
    }

    private func select(_ layout: MultiviewLayout) {
        if selection != layout { selection = layout }
    }
}

/// One half of the toggle. The selected one owns the thumb; `matchedGeometryEffect` slides it between segments.
private struct MultiviewLayoutSegment: View {
    let title: LocalizedStringKey
    let isSelected: Bool
    let minWidth: CGFloat
    let height: CGFloat
    let thumbSpace: Namespace.ID
    let action: () -> Void
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Text(title)
            .font(.subheadline)
            .foregroundStyle(.primary)
            .padding(.horizontal, 16)
            .frame(minWidth: minWidth, minHeight: height)
            .background {
                if isSelected {
                    Capsule()
                        .fill(.black.opacity(colorScheme == .dark ? 0.7 : 0.3))
                        .padding(4)
                        .matchedGeometryEffect(id: "thumb", in: thumbSpace)
                }
            }
            .contentShape(.capsule)
            .onTapGesture(perform: action)
    }
}
