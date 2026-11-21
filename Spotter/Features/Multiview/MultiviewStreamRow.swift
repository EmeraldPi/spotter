import SwiftUI
import SpotterModels

/// One selectable channel in a picker. Channels held by other tiles are shown but unavailable.
struct MultiviewStreamRow: View {
    let channel: Channel
    let detail: String
    let isUnavailable: Bool
    let onChoose: () -> Void

    var body: some View {
        Button(action: onChoose) {
            HStack(spacing: 12) {
                ChannelLogoView(url: channel.logoURL)
                VStack(alignment: .leading, spacing: 3) {
                    Text(channel.name).font(.body).foregroundStyle(.primary).lineLimit(2)
                    Text(isUnavailable ? "Already in Multiview" : detail)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                Spacer(minLength: 0)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(isUnavailable)
        .opacity(isUnavailable ? 0.5 : 1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(channel.name), \(isUnavailable ? "already in Multiview" : detail)")
        .accessibilityAddTraits(.isButton)
    }
}
