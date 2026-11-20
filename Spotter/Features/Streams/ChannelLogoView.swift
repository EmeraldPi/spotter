import SwiftUI

struct ChannelLogoView: View {
    let url: URL?

    @ScaledMetric(relativeTo: .body) private var side = 40

    var body: some View {
        AsyncImage(url: url) { phase in
            if let image = phase.image {
                image.resizable().scaledToFit().padding(4)
            } else {
                Image(systemName: "tv")
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: side, height: side)
        .background(.fill.tertiary, in: .rect(cornerRadius: 8))
        .accessibilityHidden(true)
    }
}
