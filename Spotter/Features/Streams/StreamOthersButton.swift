import SpotterModels
import SwiftUI

/// Reveals or hides the streams a long list leaves out. It stays in place, so the rows open underneath it.
struct StreamOthersButton: View {
    let shortlist: StreamShortlist
    @Binding var isExpanded: Bool

    var body: some View {
        Button {
            isExpanded.toggle()
        } label: {
            HStack {
                Text(StreamKindSelection.othersTitle(for: shortlist, isExpanded: isExpanded))
                Spacer(minLength: 12)
                Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                    .accessibilityHidden(true)
            }
            .contentShape(.rect)
        }
        .accessibilityValue(isExpanded ? "Expanded" : "Collapsed")
        .accessibilityIdentifier("stream-others")
    }
}
