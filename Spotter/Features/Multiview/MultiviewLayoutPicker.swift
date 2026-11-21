import Playback
import SwiftUI

/// Grid/Focus toggle. Same arrangement as the Games `DayPicker`: plain segmented style, fixed size, and the toolbar
/// item's own shared glass background hidden so only the picker's pill renders.
struct MultiviewLayoutPicker: View {
    @Binding var selection: MultiviewLayout
    @ScaledMetric(relativeTo: .body) private var minWidth: CGFloat = 180

    var body: some View {
        Picker("Layout", selection: $selection) {
            Text("Grid").tag(MultiviewLayout.grid)
            Text("Focus").tag(MultiviewLayout.focus)
        }
        .pickerStyle(.segmented)
        .frame(minWidth: minWidth)
        .fixedSize()
    }
}
