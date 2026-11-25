import SpotterModels
import SwiftUI

/// One selectable channel in the TV swap picker: a default list button (so focus is visible), disabled when another tile
/// already holds the channel ("Already in Multiview"). The identifier is non-visible and addresses the row in UI tests.
struct TVStreamChoiceRow: View {
    let channel: Channel
    let detail: String
    let isUnavailable: Bool
    let identifier: String
    let onChoose: () -> Void

    var body: some View {
        Button(action: onChoose) {
            HStack(spacing: 20) {
                ChannelLogoView(url: channel.logoURL)
                VStack(alignment: .leading, spacing: 6) {
                    Text(channel.name).font(.headline).lineLimit(2)
                    Text(isUnavailable ? "Already in Multiview" : detail)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                Spacer(minLength: 0)
            }
        }
        .disabled(isUnavailable)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(channel.name), \(isUnavailable ? "already in Multiview" : detail)")
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier(identifier)
    }
}
