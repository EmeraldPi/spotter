import SwiftUI

/// A round player button that opens a small native menu of tracks, with a checkmark on the current one.
struct TVTrackMenu: View {
    let title: String
    let systemImage: String
    let rows: [PlayerTrackPickerRow]
    let onSelect: (Int?) -> Void

    var body: some View {
        let selection = Binding<Int?>(get: { rows.first(where: \.isSelected)?.id }, set: { onSelect($0) })
        Menu {
            Picker(title, selection: selection) {
                ForEach(rows, id: \.id) { row in Text(row.title).tag(row.id) }
            }
            .pickerStyle(.inline)
        } label: {
            Image(systemName: systemImage)
                .font(.title3)
                .frame(minWidth: 44, minHeight: 44)
        }
        .menuStyle(.button)
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
        .accessibilityLabel(title)
        .accessibilityValue(PlayerTrackPickerRows.selectedTitle(rows) ?? "")
    }
}
