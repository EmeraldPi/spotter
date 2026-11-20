import SwiftUI
import SpotterModels

struct WatchButton: View {
    let match: StreamMatch
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 2) {
                Text("Watch").font(.headline)
                Text("\(match.channel.name) · \(match.sourceName)")
                    .font(.caption)
                    .opacity(0.85)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 4)
        }
        .buttonStyle(.glassProminent)
        .controlSize(.large)
        .accessibilityLabel("Watch, \(match.channel.name), \(match.sourceName)")
    }
}
