import SpotterModels
import SwiftUI

/// Reveals or hides the streams a long list leaves out, or the unassigned tennis channels. It stays in place, so the rows open underneath it.
struct StreamOthersButton: View {
    let title: String
    let identifier: String
    @Binding var isExpanded: Bool

    init(shortlist: StreamShortlist, isExpanded: Binding<Bool>) {
        title = StreamKindSelection.othersTitle(for: shortlist, isExpanded: isExpanded.wrappedValue)
        identifier = "stream-others"
        _isExpanded = isExpanded
    }

    init(tennisChannels: [StreamMatch], isExpanded: Binding<Bool>) {
        title = StreamKindSelection.tennisChannelsTitle(count: tennisChannels.count)
        identifier = "stream-tennis-channels"
        _isExpanded = isExpanded
    }

    var body: some View {
        Button {
            isExpanded.toggle()
        } label: {
            HStack {
                Text(title)
                Spacer(minLength: 12)
                Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                    .accessibilityHidden(true)
            }
            .contentShape(.rect)
        }
        .accessibilityValue(isExpanded ? "Expanded" : "Collapsed")
        .accessibilityIdentifier(identifier)
    }
}
